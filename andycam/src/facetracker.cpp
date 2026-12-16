#include "facetracker.h"

#include "ort_mingw.h"
#include <onnxruntime_cxx_api.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <stdexcept>
#include <vector>

#ifdef _WIN32
// From dml_provider_factory.h, which would also bring in the Direct3D 12 headers.
extern "C" OrtStatus *ORT_API_CALL OrtSessionOptionsAppendExecutionProvider_DML(OrtSessionOptions *options, int device);
#include <windows.h>
#include <dxgi1_2.h>

namespace {
struct Adapter {
    int index;
    std::string name;
    bool software;
};

// The graphics cards DirectML can use, best first: NVIDIA (a PC with a processor graphics chip
// may list that one first), then the other cards, then Windows' software one (WARP), which
// works anywhere but is no faster than the processor. DirectML numbers them as DXGI lists them.
std::vector<Adapter> adapters()
{
    std::vector<Adapter> nvidia, others, software;
    IDXGIFactory1 *factory = nullptr;
    if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), reinterpret_cast<void **>(&factory))))
        return {};
    IDXGIAdapter1 *adapter = nullptr;
    for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; ++i) {
        DXGI_ADAPTER_DESC1 desc;
        adapter->GetDesc1(&desc);
        adapter->Release();
        char name[256] = {};
        WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, name, sizeof name - 1, nullptr, nullptr);
        const bool soft = (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) || (desc.VendorId == 0x1414 && desc.DeviceId == 0x8c);
        (soft ? software : desc.VendorId == 0x10DE ? nvidia : others).push_back({int(i), name, soft});
    }
    factory->Release();
    nvidia.insert(nvidia.end(), others.begin(), others.end());
    nvidia.insert(nvidia.end(), software.begin(), software.end());
    return nvidia;
}
} // namespace
#endif

namespace {
using Clock = std::chrono::steady_clock;
double msSince(Clock::time_point start)
{
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}

std::basic_string<ORTCHAR_T> modelPath(const std::string &folder, const char *name)
{
    return (std::filesystem::u8path(folder) / name).native();
}
} // namespace

struct FaceTracker::Models {
    Ort::Env env{ORT_LOGGING_LEVEL_WARNING, "andycam"};
    std::unique_ptr<Ort::Session> detector, landmarks;
    std::string detectorInput, landmarksInput;
    std::vector<std::string> detectorOutputs, landmarksOutputs;
};

FaceTracker::FaceTracker() = default;
FaceTracker::~FaceTracker() = default;

bool FaceTracker::ready() const
{
    return models && models->detector && models->landmarks;
}

// Opens both models, on graphics card `adapter` with DirectML, or on the processor (-1).
// Throws when that cannot be done.
std::unique_ptr<FaceTracker::Models> FaceTracker::open(const std::string &folder, int adapter)
{
    auto m = std::make_unique<Models>();
    auto session = [&](const char *name) {
        Ort::SessionOptions options;
        options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        options.SetIntraOpNumThreads(2);
#ifdef _WIN32
        if (adapter >= 0) {
            // DirectML wants these two.
            options.DisableMemPattern();
            options.SetExecutionMode(ExecutionMode::ORT_SEQUENTIAL);
            if (OrtStatus *status = OrtSessionOptionsAppendExecutionProvider_DML(options, adapter)) {
                const std::string why = Ort::GetApi().GetErrorMessage(status);
                Ort::GetApi().ReleaseStatus(status);
                throw std::runtime_error(why);
            }
        }
#else
        (void)adapter;
#endif
        return std::make_unique<Ort::Session>(m->env, modelPath(folder, name).c_str(), options);
    };
    m->detector = session("det_500m.onnx");
    m->landmarks = session("2d106det.onnx");
    Ort::AllocatorWithDefaultOptions allocator;
    m->detectorInput = m->detector->GetInputNameAllocated(0, allocator).get();
    m->landmarksInput = m->landmarks->GetInputNameAllocated(0, allocator).get();
    for (size_t i = 0; i < m->detector->GetOutputCount(); ++i)
        m->detectorOutputs.push_back(m->detector->GetOutputNameAllocated(i, allocator).get());
    for (size_t i = 0; i < m->landmarks->GetOutputCount(); ++i)
        m->landmarksOutputs.push_back(m->landmarks->GetOutputNameAllocated(i, allocator).get());
    if (m->detectorOutputs.size() != 9 || m->landmarksOutputs.empty())
        throw std::runtime_error("unexpected face models");
    return m;
}

bool FaceTracker::load(const std::string &folder, std::string &error)
{
    gpuNote.clear();
#ifdef _WIN32
    for (const Adapter &card : adapters()) {
        try {
            models = open(folder, card.index);
            // A first run: some cards accept the models and fail only when used.
            const std::vector<uint8_t> grey(size_t(64) * 64 * 4, 128);
            const View still{const_cast<uint8_t *>(grey.data()), 64, 64, 64 * 4};
            detect(still);
            points(still, {8, 8, 56, 56});
            deviceName = card.name + (card.software ? " (DirectML, software: no graphics card)" : " (DirectML)");
            onGpu = !card.software;
            return true;
        } catch (const std::exception &e) {
            models.reset();
            if (!gpuNote.empty())
                gpuNote += "; ";
            gpuNote += card.name + ": " + e.what();
        }
    }
    if (gpuNote.empty())
        gpuNote = "DirectML found no graphics card";
#else
    gpuNote = "DirectML is on Windows only";
#endif
    try {
        models = open(folder, -1);
        deviceName = "CPU";
        onGpu = false;
        return true;
    } catch (const std::exception &e) {
        error = e.what();
        models.reset();
        return false;
    }
}

std::optional<std::array<float, 4>> FaceTracker::detect(const View &frame)
{
    constexpr int size = 640;
    const float scale = float(size) / std::max(frame.w, frame.h);
    // Destination -> source: the frame scaled into the top left of a 640 square.
    const float map[6] = {1 / scale, 0, 0, 0, 1 / scale, 0};
    std::vector<float> blob(size_t(3) * size * size);
    affineBlob(frame, map, size, size, 127.5f, 1 / 128.f, blob.data());
    // Pixels outside the frame were read as 0: scaled, that is -127.5/128, as the letterbox wants.
    const std::array<int64_t, 4> shape{1, 3, size, size};
    auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    Ort::Value input = Ort::Value::CreateTensor<float>(memory, blob.data(), blob.size(), shape.data(), shape.size());
    const char *inputName = models->detectorInput.c_str();
    std::vector<const char *> outputNames;
    for (const auto &name : models->detectorOutputs)
        outputNames.push_back(name.c_str());
    auto outputs = models->detector->Run(Ort::RunOptions{nullptr}, &inputName, &input, 1, outputNames.data(),
                                         outputNames.size());
    std::optional<std::array<float, 4>> best;
    float bestArea = 0;
    const int strides[3] = {8, 16, 32};
    for (int level = 0; level < 3; ++level) {
        const float *scores = outputs[level].GetTensorData<float>();
        const float *boxes = outputs[level + 3].GetTensorData<float>();
        const int stride = strides[level], cells = size / stride;
        const int anchors = cells * cells * 2;
        for (int i = 0; i < anchors; ++i) {
            if (scores[i] < 0.5f)
                continue;
            const int cell = i / 2;
            const float cx = float(cell % cells) * stride, cy = float(cell / cells) * stride;
            const float x1 = cx - boxes[i * 4] * stride, y1 = cy - boxes[i * 4 + 1] * stride;
            const float x2 = cx + boxes[i * 4 + 2] * stride, y2 = cy + boxes[i * 4 + 3] * stride;
            const float area = (x2 - x1) * (y2 - y1);
            if (area > bestArea) {
                bestArea = area;
                best = std::array<float, 4>{x1 / scale, y1 / scale, x2 / scale, y2 / scale};
            }
        }
    }
    return best;
}

FacePoints FaceTracker::points(const View &frame, const std::array<float, 4> &box)
{
    constexpr int size = 192;
    const float cx = (box[0] + box[2]) / 2, cy = (box[1] + box[3]) / 2;
    const float s = size / (std::max(box[2] - box[0], box[3] - box[1]) * 1.5f);
    const float tx = size / 2.f - cx * s, ty = size / 2.f - cy * s;
    const float map[6] = {1 / s, 0, -tx / s, 0, 1 / s, -ty / s};
    std::vector<float> blob(size_t(3) * size * size);
    affineBlob(frame, map, size, size, 0.f, 1.f, blob.data()); // the model scales its input itself
    const std::array<int64_t, 4> shape{1, 3, size, size};
    auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    Ort::Value input = Ort::Value::CreateTensor<float>(memory, blob.data(), blob.size(), shape.data(), shape.size());
    const char *inputName = models->landmarksInput.c_str();
    const char *outputName = models->landmarksOutputs[0].c_str();
    auto outputs = models->landmarks->Run(Ort::RunOptions{nullptr}, &inputName, &input, 1, &outputName, 1);
    const float *out = outputs[0].GetTensorData<float>();
    FacePoints points;
    for (int i = 0; i < 106; ++i) {
        const float x = (out[i * 2] + 1) * (size / 2.f), y = (out[i * 2 + 1] + 1) * (size / 2.f);
        points[i] = {(x - tx) / s, (y - ty) / s};
    }
    return points;
}

std::optional<FacePoints> FaceTracker::track(const View &frame, TrackTimes *times)
{
    if (!ready())
        return std::nullopt;
    ++frames;
    std::optional<std::array<float, 4>> box;
    // Between detections the box comes from the last points: faster, and steadier. The points
    // reach from the brows to the chin while the detector's box takes in the forehead, so the
    // box is placed around them the way the last detection was: never drifting down the face.
    auto bounds = [](const FacePoints &points) {
        std::array<float, 4> b{1e9f, 1e9f, -1e9f, -1e9f};
        for (const Pt &p : points) {
            b[0] = std::min(b[0], p.x), b[1] = std::min(b[1], p.y);
            b[2] = std::max(b[2], p.x), b[3] = std::max(b[3], p.y);
        }
        return b;
    };
    bool detected = false;
    if (last && frames % 15) {
        const auto b = bounds(*last);
        const float w = b[2] - b[0], h = b[3] - b[1];
        box = std::array<float, 4>{b[0] + margins[0] * w, b[1] + margins[1] * h, b[2] + margins[2] * w,
                                   b[3] + margins[3] * h};
    }
    try {
        if (!box) {
            const auto start = Clock::now();
            box = detect(frame);
            detected = true;
            if (times) {
                times->detectMs = msSince(start);
                times->detected = true;
            }
            if (!box) {
                last.reset();
                return std::nullopt;
            }
        }
        const auto start = Clock::now();
        FacePoints p = points(frame, *box);
        if (times)
            times->pointsMs = msSince(start);
        if (detected) {
            const auto b = bounds(p);
            const float w = std::max(1.f, b[2] - b[0]), h = std::max(1.f, b[3] - b[1]);
            margins = {((*box)[0] - b[0]) / w, ((*box)[1] - b[1]) / h, ((*box)[2] - b[2]) / w, ((*box)[3] - b[3]) / h};
        }
        if (last) {
            // A still face does not shimmer; a moving one is followed at once.
            float moved = 0;
            for (int i = 0; i < 106; ++i)
                moved += distance(p[i], (*last)[i]);
            moved /= 106;
            const float keep = 0.55f * std::exp(-moved / 3.f);
            for (int i = 0; i < 106; ++i)
                p[i] = (*last)[i] * keep + p[i] * (1 - keep);
        }
        float left = 1e9f, right = -1e9f;
        for (const Pt &q : p)
            left = std::min(left, q.x), right = std::max(right, q.x);
        if (right - left < 20) {
            last.reset();
            return std::nullopt;
        }
        last = p;
        return p;
    } catch (const Ort::Exception &) {
        last.reset();
        return std::nullopt;
    }
}
