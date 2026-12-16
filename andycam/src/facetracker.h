#pragma once
// Face tracking on the graphics card: two small ONNX models from InsightFace's buffalo_s
// pack (non-commercial use), run by ONNX Runtime with DirectML on the RTX card.
//   det_500m.onnx  finds the face (SCRFD)
//   2d106det.onnx  gives its 106 points (contour, brows, eyes, nose, lips)

#include "image.h"

#include <array>
#include <memory>
#include <optional>
#include <string>

using FacePoints = std::array<Pt, 106>;

struct TrackTimes {
    double detectMs = 0, pointsMs = 0;
    bool detected = false; // the detector ran on this frame
};

class FaceTracker {
public:
    FaceTracker();
    ~FaceTracker();
    // False with `error` set when the models or ONNX Runtime cannot be loaded.
    bool load(const std::string &modelFolder, std::string &error);
    bool ready() const;
    // Where the models run: the card's name and "(DirectML)", or "CPU".
    std::string device() const { return deviceName; }
    bool gpu() const { return onGpu; }
    // Why the graphics card is not used, when it is not.
    std::string gpuProblem() const { return gpuNote; }
    std::optional<FacePoints> track(const View &frame, TrackTimes *times = nullptr);
    void forget() { last.reset(); }

private:
    struct Models;
    static std::unique_ptr<Models> open(const std::string &folder, int adapter);
    std::optional<std::array<float, 4>> detect(const View &frame);
    FacePoints points(const View &frame, const std::array<float, 4> &box);

    std::unique_ptr<Models> models;
    std::string deviceName = "none";
    bool onGpu = false;
    std::string gpuNote;
    std::optional<FacePoints> last;
    int frames = 0;
    // Where the detector's box sits around the points, in parts of their width and height.
    std::array<float, 4> margins{-0.05f, -0.35f, 0.05f, 0.05f};
};
