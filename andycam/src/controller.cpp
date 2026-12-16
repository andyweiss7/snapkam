#include "controller.h"
#include "pipeline.h"

#include <QCameraFormat>
#include <QColor>
#include <QSystemTrayIcon>
#include <QVideoFrame>

#include <cmath>
#include <mutex>

namespace {
struct Lipstick {
    const char *name;
    QColor colour;
};
const Lipstick LIPSTICKS[] = {
    {"Rose", QColor(190, 40, 60)},  {"Red", QColor(185, 20, 35)},   {"Nude", QColor(185, 110, 100)},
    {"Berry", QColor(130, 25, 70)}, {"Coral", QColor(225, 85, 75)},
};
constexpr int LIPSTICK_COUNT = int(std::size(LIPSTICKS));

std::mutex virtualLock; // the worker sends while the window may stop or restart the camera

qreal clamp01(qreal v) { return std::clamp<qreal>(v, 0, 1); }
} // namespace

Controller::Controller(QString modelFolder, QObject *parent)
    : QObject(parent), pipeline(std::make_unique<Pipeline>(modelFolder.toStdString()))
{
    lipstickIdx = std::clamp(settings.value("look/lipstick", 0).toInt(), 0, LIPSTICK_COUNT - 1);
    outHeight = settings.value("output/height", 1080).toInt() == 720 ? 720 : 1080;
    pushLook();

    pipeline->onFrame = [this](const QImage &frame) {
        {
            std::lock_guard<std::mutex> hold(virtualLock);
            virtualCamera.send(frame);
        }
        // One picture on its way to the window at a time: a busy window skips some, never lags.
        if (showPreview && !previewPending.exchange(true))
            QMetaObject::invokeMethod(this, [this, frame] { showFrame(frame); }, Qt::QueuedConnection);
    };
    capture.setVideoSink(&cameraSink);
    connect(&cameraSink, &QVideoSink::videoFrameChanged, this, [this](const QVideoFrame &frame) {
        pipeline->push(frame);
    });
    connect(&stillTimer, &QTimer::timeout, this, [this] { pipeline->push(QVideoFrame(still)); });
    connect(&statsTimer, &QTimer::timeout, this, [this] {
        const auto s = pipeline->stats();
        deviceText = QString::fromStdString(s.device);
        gpu = s.gpu;
        trackerProblem = QString::fromStdString(s.error);
        gpuWhy = QString::fromStdString(s.gpuProblem);
        face = s.face;
        framesPerSecond = s.fps;
        trackTime = s.trackMs;
        filterTime = s.filterMs;
        emit statsChanged();
    });
    statsTimer.start(500);

    connect(&devices, &QMediaDevices::videoInputsChanged, this, &Controller::refreshCameras);
    refreshCameras();
    startOsc();
}

Controller::~Controller()
{
    capture.setCamera(nullptr);
    delete camera;
    pipeline.reset(); // stops the worker before the virtual camera goes
    std::lock_guard<std::mutex> hold(virtualLock);
    virtualCamera.stop();
}

// ---- The camera ----------------------------------------------------------------------------

void Controller::refreshCameras()
{
    cameraList = QMediaDevices::videoInputs();
    cameraNames.clear();
    for (const auto &device : cameraList)
        cameraNames << device.description();
    emit camerasChanged();
    if (!still.isNull())
        return;
    // The camera chosen last time, found by its id, else by its name, else the first.
    const QString id = settings.value("camera/id").toString(), name = settings.value("camera/name").toString();
    int found = -1;
    for (int i = 0; i < cameraList.size() && found < 0; ++i)
        if (cameraList[i].id() == id.toUtf8())
            found = i;
    for (int i = 0; i < cameraList.size() && found < 0; ++i)
        if (cameraList[i].description() == name)
            found = i;
    if (found < 0 && !cameraList.isEmpty())
        found = 0;
    // Still open and still there: nothing to do.
    if (camera && cameraIdx >= 0 && cameraIdx < cameraList.size() && cameraList[cameraIdx] == camera->cameraDevice())
        return;
    openCamera(found, false);
}

void Controller::setCameraIndex(int index)
{
    if (index != cameraIdx)
        openCamera(index, true);
}

void Controller::openCamera(int index, bool remember)
{
    capture.setCamera(nullptr);
    delete camera;
    cameraIdx = -1;
    cameraInfo.clear();
    cameraProblem.clear();
    if (index < 0 || index >= cameraList.size()) {
        cameraProblem = cameraList.isEmpty() ? tr("No camera found.") : QString();
        emit cameraChanged();
        return;
    }
    const QCameraDevice device = cameraList[index];
    camera = new QCamera(device, this);
    // The smallest mode that fills the output at 30 frames a second (the Cam Link: 1080p).
    const QSize size = outputSize();
    QCameraFormat chosen;
    std::pair<bool, qint64> chosenRank;
    for (const auto &format : device.videoFormats()) {
        const QSize r = format.resolution();
        if (r.width() < size.width() || r.height() < size.height())
            continue;
        const auto rank = std::pair{format.maxFrameRate() < 29.0f, qint64(r.width()) * r.height()};
        if (chosen.isNull() || rank < chosenRank)
            chosen = format, chosenRank = rank;
    }
    if (chosen.isNull()) // a camera smaller than the output: its biggest mode
        for (const auto &format : device.videoFormats())
            if (chosen.isNull() || format.resolution().width() * format.resolution().height() >
                                       chosen.resolution().width() * chosen.resolution().height())
                chosen = format;
    if (!chosen.isNull()) {
        camera->setCameraFormat(chosen);
        cameraInfo = tr("%1 × %2 at %3 fps").arg(chosen.resolution().width()).arg(chosen.resolution().height())
                         .arg(std::lround(chosen.maxFrameRate()));
    }
    connect(camera, &QCamera::errorOccurred, this, [this](QCamera::Error, const QString &message) {
        cameraProblem = message;
        emit cameraChanged();
    });
    capture.setCamera(camera);
    camera->start();
    cameraIdx = index;
    if (remember) {
        settings.setValue("camera/id", QString::fromUtf8(device.id()));
        settings.setValue("camera/name", device.description());
    }
    emit cameraChanged();
}

void Controller::useStill(const QImage &picture)
{
    capture.setCamera(nullptr);
    delete camera;
    still = picture.convertToFormat(QImage::Format_RGB32);
    cameraIdx = -1;
    cameraProblem.clear();
    cameraInfo = tr("Test picture, %1 × %2").arg(still.width()).arg(still.height());
    emit cameraChanged();
    stillTimer.start(33);
}

// ---- The filter ----------------------------------------------------------------------------

QString Controller::filter() const
{
    const QString name = settings.value("look/filter", "girl").toString();
    return name == "none" || name == "test" ? name : QStringLiteral("girl");
}

void Controller::setFilter(const QString &name)
{
    if (name == filter() || (name != "none" && name != "girl" && name != "test"))
        return;
    settings.setValue("look/filter", name);
    pushLook();
}

qreal Controller::shape() const { return settings.value("look/shape", 0.7).toReal(); }
qreal Controller::skin() const { return settings.value("look/skin", 0.7).toReal(); }
qreal Controller::makeup() const { return settings.value("look/makeup", 0.7).toReal(); }
bool Controller::mirror() const { return settings.value("look/mirror", true).toBool(); }

void Controller::setShape(qreal v)
{
    settings.setValue("look/shape", clamp01(v));
    pushLook();
}

void Controller::setSkin(qreal v)
{
    settings.setValue("look/skin", clamp01(v));
    pushLook();
}

void Controller::setMakeup(qreal v)
{
    settings.setValue("look/makeup", clamp01(v));
    pushLook();
}

void Controller::setLipstick(int index)
{
    lipstickIdx = std::clamp(index, 0, LIPSTICK_COUNT - 1);
    settings.setValue("look/lipstick", lipstickIdx);
    pushLook();
}

void Controller::setMirror(bool on)
{
    settings.setValue("look/mirror", on);
    pushLook();
}

QStringList Controller::lipsticks() const
{
    QStringList names;
    for (const auto &l : LIPSTICKS)
        names << tr(l.name);
    return names;
}

QStringList Controller::lipstickColors() const
{
    QStringList colours;
    for (const auto &l : LIPSTICKS)
        colours << l.colour.name();
    return colours;
}

// Hands the current choices to the worker: the next frame uses them.
void Controller::pushLook()
{
    PipelineSettings s;
    s.filter = filter();
    s.look.shape = float(shape());
    s.look.skin = float(skin());
    s.look.makeup = float(makeup());
    const QColor c = LIPSTICKS[lipstickIdx].colour;
    s.look.lipstick = {uint8_t(c.blue()), uint8_t(c.green()), uint8_t(c.red())};
    s.mirror = mirror();
    s.size = outputSize();
    pipeline->setSettings(s);
    emit lookChanged();
}

// ---- The virtual camera --------------------------------------------------------------------

void Controller::startVirtual()
{
    QString error;
    {
        std::lock_guard<std::mutex> hold(virtualLock);
        if (!virtualCamera.start(outputSize(), error))
            virtualProblem = error;
        else
            virtualProblem.clear();
    }
    emit virtualChanged();
}

void Controller::toggleVirtual()
{
    if (virtualCamera.running()) {
        std::lock_guard<std::mutex> hold(virtualLock);
        virtualCamera.stop();
        virtualProblem.clear();
    } else {
        startVirtual();
        return;
    }
    emit virtualChanged();
}

void Controller::setOutputHeight(int height)
{
    height = height == 720 ? 720 : 1080;
    if (height == outHeight)
        return;
    outHeight = height;
    settings.setValue("output/height", height);
    pushLook();
    if (virtualCamera.running())
        startVirtual(); // restarts it at the new size
    if (cameraIdx >= 0)
        openCamera(cameraIdx, false); // a camera mode that fits the new size
    emit virtualChanged();
}

// ---- Settings ------------------------------------------------------------------------------

bool Controller::startMinimized() const { return settings.value("startMinimized", false).toBool(); }
void Controller::setStartMinimized(bool on)
{
    settings.setValue("startMinimized", on);
    emit settingsChanged();
}

bool Controller::closeToTray() const { return settings.value("closeToTray", true).toBool(); }
void Controller::setCloseToTray(bool on)
{
    settings.setValue("closeToTray", on);
    emit settingsChanged();
}

int Controller::oscPort() const { return settings.value("osc/port", 9010).toInt(); }
void Controller::setOscPort(int port)
{
    if (port < 1 || port > 65535 || port == oscPort())
        return;
    settings.setValue("osc/port", port);
    startOsc();
}

bool Controller::trayAvailable() { return QSystemTrayIcon::isSystemTrayAvailable(); }

void Controller::startOsc()
{
    QString error;
    osc.onMessage = [this](const OscMessage &m) { onOsc(m); };
    if (osc.listen(QHostAddress::LocalHost, quint16(oscPort()), error))
        oscText = tr("Listening on %1").arg(osc.where());
    else
        oscText = error;
    emit settingsChanged();
}

// /andycam/filter none|girl|test (or 0, 1, 2)   /andycam/shape 0..1   /andycam/skin 0..1
// /andycam/makeup 0..1   /andycam/lipstick 0..4   /andycam/mirror 0|1   /andycam/virtual 0|1
void Controller::onOsc(const OscMessage &m)
{
    if (m.arguments.isEmpty())
        return;
    const QVariant a = m.arguments.first();
    const QString what = m.address.toLower();
    if (what == "/andycam/filter") {
        static const QStringList names{"none", "girl", "test"};
        const QString name = a.typeId() == QMetaType::QString ? a.toString().toLower() : names.value(a.toInt(), "none");
        setFilter(name);
    } else if (what == "/andycam/shape") {
        setShape(a.toReal());
    } else if (what == "/andycam/skin") {
        setSkin(a.toReal());
    } else if (what == "/andycam/makeup") {
        setMakeup(a.toReal());
    } else if (what == "/andycam/lipstick") {
        setLipstick(a.toInt());
    } else if (what == "/andycam/mirror") {
        setMirror(a.toBool());
    } else if (what == "/andycam/virtual") {
        if (a.toBool() != virtualCamera.running())
            toggleVirtual();
    }
}

// ---- The window's picture ------------------------------------------------------------------

void Controller::setPreview(QVideoSink *sink)
{
    previewSink = sink;
    emit previewChanged();
}

void Controller::setPreviewShown(bool shown)
{
    if (shown == showPreview)
        return;
    showPreview = shown;
    emit previewChanged();
}

void Controller::showFrame(const QImage &frame)
{
    previewPending = false;
    if (previewSink && showPreview)
        previewSink->setVideoFrame(QVideoFrame(frame));
}
