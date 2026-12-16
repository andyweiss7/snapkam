#pragma once
// The "ANDY Cam" camera that OBS and other programs see: a DirectShow source filter
// (camera/andycam-camera64.dll, registered by build.bat) fed with our frames.

#include <QImage>
#include <QSize>
#include <QString>

class VirtualCamera {
public:
    ~VirtualCamera();
    bool installed() const;
    // Starts sending frames of `size`. False, with `error` set, when the camera is
    // not installed or another program already sends to it.
    bool start(QSize size, QString &error);
    void send(const QImage &frame); // any format; scaled to the size given to start()
    void stop();
    bool running() const { return camera != nullptr; }
    QSize size() const { return frameSize; }

private:
    void *library = nullptr;
    void *camera = nullptr;
    void (*deleteCamera)(void *) = nullptr;
    void (*sendFrame)(void *, const void *) = nullptr;
    QSize frameSize;
};
