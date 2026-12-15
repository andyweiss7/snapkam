#include "maxineface.h"

#include <QMutex>
#include <QMutexLocker>
#include <atomic>
#include <cstdio>

#ifdef Q_OS_WIN
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QStringList>
#include <vector>
#include <windows.h>
#endif

namespace MaxineFace {
namespace {

std::atomic<bool> wantedFlag { false };
std::atomic<bool> readyFlag { false };
QMutex mutex;
QString statusText = QStringLiteral("NVIDIA Maxine n'est pas chargé.");

} // namespace

void setWanted(bool wanted) { wantedFlag = wanted; }
bool wanted() { return wantedFlag; }
bool ready() { return readyFlag; }

QString status()
{
    QMutexLocker lock(&mutex);
    return statusText;
}

#ifndef Q_OS_WIN

bool start()
{
    QMutexLocker lock(&mutex);
    statusText = QStringLiteral("NVIDIA Maxine n'existe que sous Windows.");
    return false;
}

bool locate(const QImage &, QList<Landmarks> &) { return false; }
void reset() { }

#else

namespace {

// The parts of the SDK's C interface used here (nvAR.h, nvAR_defs.h, nvCVImage.h; MIT,
// NVIDIA). Only declared, never linked: the functions are taken from the DLLs at run time.
using NvCV_Status = int;
constexpr NvCV_Status NVCV_SUCCESS = 0;
using NvAR_FeatureHandle = struct nvAR_Feature *;
using CUstream = struct CUstream_st *;

enum { NVCV_U8 = 1, NVCV_RGBA = 6, NVCV_BGRA = 7, NVCV_BGR = 5 };
enum { NVCV_CHUNKY = 0, NVCV_CPU = 0, NVCV_GPU = 1 };

struct NvCVImage {
    unsigned int width;
    unsigned int height;
    signed int pitch;
    int pixelFormat;
    int componentType;
    unsigned char pixelBytes;
    unsigned char componentBytes;
    unsigned char numComponents;
    unsigned char planar;
    unsigned char gpuMem;
    unsigned char colorspace;
    unsigned char reserved[2];
    void *pixels;
    void *deletePtr;
    void (*deleteProc)(void *p);
    unsigned long long bufferBytes;
};

struct NvAR_Rect { float x, y, width, height; };
struct NvAR_BBoxes { NvAR_Rect *boxes; uint8_t num_boxes; uint8_t max_boxes; };
struct NvAR_Point2f { float x, y; };
struct NvAR_Quaternion { float x, y, z, w; };

#define NVAR_CONFIG(name) "NvAR_Parameter_Config_" #name
#define NVAR_INPUT(name) "NvAR_Parameter_Input_" #name
#define NVAR_OUTPUT(name) "NvAR_Parameter_Output_" #name

struct Api {
    NvCV_Status (*create)(const char *, NvAR_FeatureHandle *) = nullptr;
    NvCV_Status (*destroy)(NvAR_FeatureHandle) = nullptr;
    NvCV_Status (*load)(NvAR_FeatureHandle) = nullptr;
    NvCV_Status (*run)(NvAR_FeatureHandle) = nullptr;
    NvCV_Status (*setU32)(NvAR_FeatureHandle, const char *, unsigned int) = nullptr;
    NvCV_Status (*getU32)(NvAR_FeatureHandle, const char *, unsigned int *) = nullptr;
    NvCV_Status (*setString)(NvAR_FeatureHandle, const char *, const char *) = nullptr;
    NvCV_Status (*setObject)(NvAR_FeatureHandle, const char *, void *, unsigned long) = nullptr;
    NvCV_Status (*setF32Array)(NvAR_FeatureHandle, const char *, float *, int) = nullptr;
    NvCV_Status (*setCudaStream)(NvAR_FeatureHandle, const char *, CUstream) = nullptr;
    NvCV_Status (*streamCreate)(CUstream *) = nullptr;
    NvCV_Status (*streamDestroy)(CUstream) = nullptr;
    NvCV_Status (*imageInit)(NvCVImage *, unsigned, unsigned, int, void *, int, int, unsigned, unsigned) = nullptr;
    NvCV_Status (*imageAlloc)(NvCVImage *, unsigned, unsigned, int, int, unsigned, unsigned, unsigned) = nullptr;
    void (*imageDealloc)(NvCVImage *) = nullptr;
    NvCV_Status (*imageTransfer)(const NvCVImage *, NvCVImage *, float, CUstream, NvCVImage *) = nullptr;
    const char *(*errorString)(NvCV_Status) = nullptr;
};

struct Engine {
    Api api;
    HMODULE arLib = nullptr;
    HMODULE imageLib = nullptr;
    CUstream stream = nullptr;
    NvAR_FeatureHandle handle = nullptr;
    NvCVImage gpuImage { };
    NvCVImage cpuImage { };
    NvCVImage staging { };
    unsigned width = 0;
    unsigned height = 0;
    unsigned points = 0;
    std::vector<NvAR_Point2f> landmarks;
    std::vector<float> confidence;
    std::vector<NvAR_Quaternion> pose;
    std::vector<NvAR_Rect> boxes;
    NvAR_BBoxes boxList { };
    bool tried = false;
    int failures = 0;
};

Engine engine;

QString errorText(NvCV_Status code)
{
    if (engine.api.errorString) {
        if (const char *text = engine.api.errorString(code))
            return QStringLiteral("%1 (%2)").arg(QString::fromLatin1(text)).arg(code);
    }
    return QStringLiteral("erreur %1").arg(code);
}

template <typename F>
bool take(HMODULE first, HMODULE second, const char *name, F &function)
{
    FARPROC address = first ? GetProcAddress(first, name) : nullptr;
    if (!address && second)
        address = GetProcAddress(second, name);
    function = reinterpret_cast<F>(reinterpret_cast<void *>(address));
    return function != nullptr;
}

// Where the SDK may be: NV_AR_SDK_PATH, then its installer's folder.
QStringList sdkFolders()
{
    QStringList folders;
    const QString given = qEnvironmentVariable("NV_AR_SDK_PATH");
    if (!given.isEmpty() && given != QLatin1String("USE_APP_PATH"))
        folders << given;
    for (const char *variable : { "ProgramFiles", "ProgramW6432" }) {
        const QString programs = qEnvironmentVariable(variable);
        if (!programs.isEmpty())
            folders << QDir(programs).filePath(QStringLiteral("NVIDIA Corporation/NVIDIA AR SDK"));
    }
    folders.removeDuplicates();
    return folders;
}

// The folder holding nvARPose.dll inside `root`, which may be a few folders down.
QString dllFolder(const QString &root)
{
    if (QFileInfo::exists(QDir(root).filePath(QStringLiteral("nvARPose.dll"))))
        return root;
    QDirIterator it(root, { QStringLiteral("nvARPose.dll") }, QDir::Files, QDirIterator::Subdirectories);
    return it.hasNext() ? QFileInfo(it.next()).absolutePath() : QString();
}

// Model folders to try, best first. An empty entry lets the SDK use its own default.
QStringList modelFolders(const QString &root)
{
    QStringList folders;
    const QString given = qEnvironmentVariable("NVAR_MODEL_DIR");
    if (!given.isEmpty())
        folders << given;
    if (!root.isEmpty()) {
        const QString direct = QDir(root).filePath(QStringLiteral("models"));
        if (QFileInfo(direct).isDir())
            folders << direct;
        QDirIterator it(root, QDir::Dirs | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext() && folders.size() < 8) {
            const QString path = it.next();
            if (QFileInfo(path).fileName().compare(QLatin1String("models"), Qt::CaseInsensitive) == 0 && !folders.contains(path))
                folders << path;
        }
    }
    folders << QString();
    return folders;
}

void dropHandle()
{
    if (engine.handle)
        engine.api.destroy(engine.handle);
    engine.handle = nullptr;
    if (engine.api.imageDealloc) {
        engine.api.imageDealloc(&engine.gpuImage);
        engine.api.imageDealloc(&engine.staging);
    }
    engine.gpuImage = NvCVImage { };
    engine.staging = NvCVImage { };
    engine.width = engine.height = 0;
}

// Makes the landmark feature for frames of this size. With `modelDir` empty the SDK's default.
bool makeHandle(unsigned width, unsigned height, const QString &modelDir, QString &why)
{
    Api &api = engine.api;
    dropHandle();
    NvCV_Status err = api.create("LandmarkDetection", &engine.handle);
    if (err != NVCV_SUCCESS) {
        engine.handle = nullptr;
        why = QStringLiteral("création du suivi : %1").arg(errorText(err));
        return false;
    }
    const QByteArray dir = QDir::toNativeSeparators(modelDir).toLocal8Bit();
    if (!modelDir.isEmpty())
        api.setString(engine.handle, NVAR_CONFIG(ModelDir), dir.constData());
    api.setCudaStream(engine.handle, NVAR_CONFIG(CUDAStream), engine.stream);
    api.setU32(engine.handle, NVAR_CONFIG(BatchSize), 1);
    api.setU32(engine.handle, NVAR_CONFIG(Temporal), 0xFFFFFFFFu); // steadier points from frame to frame
    api.setU32(engine.handle, NVAR_CONFIG(Landmarks_Size), 68);
    api.setU32(engine.handle, NVAR_CONFIG(LandmarksConfidence_Size), 68);
    api.setU32(engine.handle, NVAR_CONFIG(Mode), 1); // the more accurate model; an RTX card has the time
    err = api.load(engine.handle);
    if (err != NVCV_SUCCESS) {
        why = QStringLiteral("chargement du modèle%1 : %2")
                  .arg(modelDir.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(QDir::toNativeSeparators(modelDir)))
                  .arg(errorText(err));
        api.destroy(engine.handle);
        engine.handle = nullptr;
        return false;
    }
    unsigned points = 68;
    if (api.getU32(engine.handle, NVAR_CONFIG(Landmarks_Size), &points) != NVCV_SUCCESS || points < 68)
        points = 68;
    engine.points = points;
    engine.landmarks.assign(points, NvAR_Point2f { 0, 0 });
    engine.confidence.assign(points, 0.0f);
    engine.pose.assign(1, NvAR_Quaternion { 0, 0, 0, 1 });
    engine.boxes.assign(25, NvAR_Rect { 0, 0, 0, 0 });
    engine.boxList.boxes = engine.boxes.data();
    engine.boxList.max_boxes = 25;
    engine.boxList.num_boxes = 0;

    err = api.imageAlloc(&engine.gpuImage, width, height, NVCV_BGR, NVCV_U8, NVCV_CHUNKY, NVCV_GPU, 1);
    if (err != NVCV_SUCCESS) {
        why = QStringLiteral("mémoire de la carte graphique : %1").arg(errorText(err));
        dropHandle();
        return false;
    }
    api.setObject(engine.handle, NVAR_INPUT(Image), &engine.gpuImage, sizeof(NvCVImage));
    api.setObject(engine.handle, NVAR_OUTPUT(Landmarks), engine.landmarks.data(), sizeof(NvAR_Point2f));
    api.setF32Array(engine.handle, NVAR_OUTPUT(LandmarksConfidence), engine.confidence.data(), int(points));
    api.setObject(engine.handle, NVAR_OUTPUT(Pose), engine.pose.data(), sizeof(NvAR_Quaternion));
    api.setObject(engine.handle, NVAR_OUTPUT(BoundingBoxes), &engine.boxList, sizeof(NvAR_BBoxes));
    engine.width = width;
    engine.height = height;
    return true;
}

QString lastModelDir;

} // namespace

bool start()
{
    QMutexLocker lock(&mutex);
    if (engine.tried)
        return readyFlag;
    engine.tried = true;

    QString root;
    QString folder;
    for (const QString &candidate : sdkFolders()) {
        if (!QFileInfo(candidate).isDir())
            continue;
        folder = dllFolder(candidate);
        if (!folder.isEmpty()) {
            root = candidate;
            break;
        }
    }
    if (!folder.isEmpty())
        SetDllDirectoryW(reinterpret_cast<const wchar_t *>(QDir::toNativeSeparators(folder).utf16()));
    engine.arLib = LoadLibraryW(L"nvARPose.dll");
    engine.imageLib = LoadLibraryW(L"NVCVImage.dll");
    if (!folder.isEmpty())
        SetDllDirectoryW(nullptr);
    if (!engine.arLib) {
        statusText = QStringLiteral("NVIDIA AR SDK introuvable (nvARPose.dll). Installe-le depuis le site NVIDIA Maxine, "
                                    "ou donne son dossier dans la variable NV_AR_SDK_PATH.");
        fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
        return false;
    }

    Api &api = engine.api;
    HMODULE ar = engine.arLib;
    HMODULE image = engine.imageLib;
    bool ok = take(ar, nullptr, "NvAR_Create", api.create) && take(ar, nullptr, "NvAR_Destroy", api.destroy) &&
              take(ar, nullptr, "NvAR_Load", api.load) && take(ar, nullptr, "NvAR_Run", api.run) &&
              take(ar, nullptr, "NvAR_SetU32", api.setU32) && take(ar, nullptr, "NvAR_GetU32", api.getU32) &&
              take(ar, nullptr, "NvAR_SetString", api.setString) && take(ar, nullptr, "NvAR_SetObject", api.setObject) &&
              take(ar, nullptr, "NvAR_SetF32Array", api.setF32Array) &&
              take(ar, nullptr, "NvAR_SetCudaStream", api.setCudaStream) &&
              take(ar, nullptr, "NvAR_CudaStreamCreate", api.streamCreate) &&
              take(ar, nullptr, "NvAR_CudaStreamDestroy", api.streamDestroy) &&
              take(image, ar, "NvCVImage_Init", api.imageInit) && take(image, ar, "NvCVImage_Alloc", api.imageAlloc) &&
              take(image, ar, "NvCVImage_Dealloc", api.imageDealloc) &&
              take(image, ar, "NvCVImage_Transfer", api.imageTransfer);
    take(image, ar, "NvCV_GetErrorStringFromCode", api.errorString);
    if (!ok) {
        statusText = QStringLiteral("NVIDIA AR SDK trop ancien ou incomplet (fonctions manquantes).");
        fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
        return false;
    }
    NvCV_Status err = api.streamCreate(&engine.stream);
    if (err != NVCV_SUCCESS) {
        statusText = QStringLiteral("CUDA indisponible : %1. Pilote NVIDIA à jour ?").arg(errorText(err));
        fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
        return false;
    }
    // Load the model once now, on a small frame, so a missing model shows here and not mid-stream.
    QString why;
    bool loaded = false;
    for (const QString &dir : modelFolders(root)) {
        if (makeHandle(640, 360, dir, why)) {
            lastModelDir = dir;
            loaded = true;
            break;
        }
        fprintf(stderr, "maxine: %s\n", qPrintable(why));
    }
    if (!loaded) {
        statusText = QStringLiteral("NVIDIA Maxine n'a pas pu charger son modèle de visage : %1").arg(why);
        return false;
    }
    statusText = QStringLiteral("NVIDIA Maxine actif sur la carte graphique (%1 points%2).")
                     .arg(engine.points)
                     .arg(lastModelDir.isEmpty() ? QString()
                                                 : QStringLiteral(", modèles : %1").arg(QDir::toNativeSeparators(lastModelDir)));
    fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
    readyFlag = true;
    return true;
}

void reset()
{
    QMutexLocker lock(&mutex);
    // A new feature forgets the face it was smoothing; made again at the next frame.
    if (readyFlag)
        dropHandle();
}

bool locate(const QImage &source, QList<Landmarks> &faces)
{
    faces.clear();
    if (!readyFlag || source.isNull())
        return false;
    QMutexLocker lock(&mutex);
    Api &api = engine.api;
    QImage frame = source;
    int format = NVCV_RGBA;
    if (frame.format() == QImage::Format_ARGB32 || frame.format() == QImage::Format_RGB32 ||
        frame.format() == QImage::Format_ARGB32_Premultiplied) {
        format = NVCV_BGRA; // 0xAARRGGBB words: B, G, R, A in memory
    } else if (frame.format() != QImage::Format_RGBA8888 && frame.format() != QImage::Format_RGBX8888 &&
               frame.format() != QImage::Format_RGBA8888_Premultiplied) {
        frame = frame.convertToFormat(QImage::Format_RGBA8888);
    }
    const unsigned width = unsigned(frame.width());
    const unsigned height = unsigned(frame.height());
    if (!engine.handle || width != engine.width || height != engine.height) {
        QString why;
        if (!makeHandle(width, height, lastModelDir, why)) {
            statusText = QStringLiteral("NVIDIA Maxine arrêté : %1").arg(why);
            fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
            readyFlag = false;
            return false;
        }
    }
    NvCV_Status err = api.imageInit(&engine.cpuImage, width, height, int(frame.bytesPerLine()),
                                    const_cast<uchar *>(frame.constBits()), format, NVCV_U8, NVCV_CHUNKY, NVCV_CPU);
    if (err == NVCV_SUCCESS)
        err = api.imageTransfer(&engine.cpuImage, &engine.gpuImage, 1.0f, engine.stream, &engine.staging);
    if (err == NVCV_SUCCESS) {
        engine.boxList.num_boxes = 0;
        err = api.run(engine.handle);
    }
    if (err != NVCV_SUCCESS) {
        if (++engine.failures >= 30) {
            statusText = QStringLiteral("NVIDIA Maxine arrêté après des erreurs : %1").arg(errorText(err));
            fprintf(stderr, "maxine: %s\n", qPrintable(statusText));
            readyFlag = false;
        }
        return false;
    }
    engine.failures = 0;
    if (engine.boxList.num_boxes == 0)
        return true;
    Landmarks points;
    for (unsigned i = 0; i < 68; ++i)
        points[i] = QPointF(engine.landmarks[i].x, engine.landmarks[i].y);
    faces.append(points);
    return true;
}

#endif // Q_OS_WIN

} // namespace MaxineFace
