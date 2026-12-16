#pragma once
// What the window shows and changes: the camera, the filter and its sliders, the virtual
// camera, the settings, and the numbers of the TEST filter. The frames themselves go
// through a worker thread (pipeline.h), so the window never waits for them.

#include "oscserver.h"
#include "virtualcamera.h"

#include <QCamera>
#include <QMediaCaptureSession>
#include <QMediaDevices>
#include <QObject>
#include <QPointer>
#include <QSettings>
#include <QStringList>
#include <QTimer>
#include <QVideoSink>

#include <atomic>
#include <memory>

class Pipeline;

class Controller : public QObject {
    Q_OBJECT
    // The camera
    Q_PROPERTY(QStringList cameras READ cameras NOTIFY camerasChanged)
    Q_PROPERTY(int cameraIndex READ cameraIndex WRITE setCameraIndex NOTIFY cameraChanged)
    Q_PROPERTY(QString cameraText READ cameraText NOTIFY cameraChanged)
    Q_PROPERTY(QString cameraError READ cameraError NOTIFY cameraChanged)
    // The filter
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY lookChanged)
    Q_PROPERTY(qreal shape READ shape WRITE setShape NOTIFY lookChanged)
    Q_PROPERTY(qreal skin READ skin WRITE setSkin NOTIFY lookChanged)
    Q_PROPERTY(qreal makeup READ makeup WRITE setMakeup NOTIFY lookChanged)
    Q_PROPERTY(int lipstick READ lipstick WRITE setLipstick NOTIFY lookChanged)
    Q_PROPERTY(QStringList lipsticks READ lipsticks CONSTANT)
    Q_PROPERTY(QStringList lipstickColors READ lipstickColors CONSTANT)
    Q_PROPERTY(bool mirror READ mirror WRITE setMirror NOTIFY lookChanged)
    // The virtual camera
    Q_PROPERTY(bool virtualOn READ virtualOn NOTIFY virtualChanged)
    Q_PROPERTY(QString virtualError READ virtualError NOTIFY virtualChanged)
    Q_PROPERTY(int outputHeight READ outputHeight WRITE setOutputHeight NOTIFY virtualChanged)
    // Settings
    Q_PROPERTY(bool startMinimized READ startMinimized WRITE setStartMinimized NOTIFY settingsChanged)
    Q_PROPERTY(bool closeToTray READ closeToTray WRITE setCloseToTray NOTIFY settingsChanged)
    Q_PROPERTY(int oscPort READ oscPort WRITE setOscPort NOTIFY settingsChanged)
    Q_PROPERTY(QString oscStatus READ oscStatus NOTIFY settingsChanged)
    Q_PROPERTY(bool trayAvailable READ trayAvailable CONSTANT)
    // What the frames cost, refreshed twice a second
    Q_PROPERTY(QString device READ device NOTIFY statsChanged)
    Q_PROPERTY(bool onGpu READ onGpu NOTIFY statsChanged)
    Q_PROPERTY(QString trackerError READ trackerError NOTIFY statsChanged)
    Q_PROPERTY(QString gpuProblem READ gpuProblem NOTIFY statsChanged)
    Q_PROPERTY(bool faceFound READ faceFound NOTIFY statsChanged)
    Q_PROPERTY(qreal fps READ fps NOTIFY statsChanged)
    Q_PROPERTY(qreal trackMs READ trackMs NOTIFY statsChanged)
    Q_PROPERTY(qreal filterMs READ filterMs NOTIFY statsChanged)
    // The window's picture: VideoOutput's sink, and whether it is seen at all.
    Q_PROPERTY(QVideoSink *preview READ preview WRITE setPreview NOTIFY previewChanged)
    Q_PROPERTY(bool previewShown READ previewShown WRITE setPreviewShown NOTIFY previewChanged)

public:
    explicit Controller(QString modelFolder, QObject *parent = nullptr);
    ~Controller() override;

    QStringList cameras() const { return cameraNames; }
    int cameraIndex() const { return cameraIdx; }
    void setCameraIndex(int index);
    QString cameraText() const { return cameraInfo; }
    QString cameraError() const { return cameraProblem; }

    QString filter() const;
    void setFilter(const QString &name);
    qreal shape() const;
    void setShape(qreal value);
    qreal skin() const;
    void setSkin(qreal value);
    qreal makeup() const;
    void setMakeup(qreal value);
    int lipstick() const { return lipstickIdx; }
    void setLipstick(int index);
    QStringList lipsticks() const;
    QStringList lipstickColors() const;
    bool mirror() const;
    void setMirror(bool on);

    bool virtualOn() const { return virtualCamera.running(); }
    QString virtualError() const { return virtualProblem; }
    int outputHeight() const { return outHeight; }
    void setOutputHeight(int height);
    Q_INVOKABLE void toggleVirtual();
    void startVirtual();

    bool startMinimized() const;
    void setStartMinimized(bool on);
    bool closeToTray() const;
    void setCloseToTray(bool on);
    int oscPort() const;
    void setOscPort(int port);
    QString oscStatus() const { return oscText; }
    static bool trayAvailable();

    QString device() const { return deviceText; }
    bool onGpu() const { return gpu; }
    QString trackerError() const { return trackerProblem; }
    QString gpuProblem() const { return gpuWhy; }
    bool faceFound() const { return face; }
    qreal fps() const { return framesPerSecond; }
    qreal trackMs() const { return trackTime; }
    qreal filterMs() const { return filterTime; }

    QVideoSink *preview() const { return previewSink; }
    void setPreview(QVideoSink *sink);
    bool previewShown() const { return showPreview; }
    void setPreviewShown(bool shown);

    // For testing without a camera: a picture shown as if it came from one.
    void useStill(const QImage &picture);
    Q_INVOKABLE void refreshCameras();

signals:
    void camerasChanged();
    void cameraChanged();
    void lookChanged();
    void virtualChanged();
    void settingsChanged();
    void statsChanged();
    void previewChanged();

private:
    void openCamera(int index, bool remember);
    void pushLook();
    void startOsc();
    void onOsc(const OscMessage &message);
    void showFrame(const QImage &frame);
    QSize outputSize() const { return {outHeight * 16 / 9, outHeight}; }

    QSettings settings{"ANDY Cam", "ANDY Cam"};
    std::unique_ptr<Pipeline> pipeline;
    QMediaDevices devices;
    QMediaCaptureSession capture;
    QVideoSink cameraSink;
    QPointer<QCamera> camera;
    QList<QCameraDevice> cameraList;
    QStringList cameraNames;
    int cameraIdx = -1;
    QString cameraInfo, cameraProblem;
    QImage still;
    QTimer stillTimer, statsTimer;

    int lipstickIdx = 0;
    VirtualCamera virtualCamera;
    QString virtualProblem;
    int outHeight = 1080;

    OscServer osc;
    QString oscText;

    QString deviceText, trackerProblem, gpuWhy;
    bool gpu = false, face = false;
    qreal framesPerSecond = 0, trackTime = 0, filterTime = 0;

    QPointer<QVideoSink> previewSink;
    std::atomic_bool showPreview{true}, previewPending{false};
};
