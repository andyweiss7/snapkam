#pragma once
// The frame worker: one thread that takes the newest camera frame, finds the face, draws the
// chosen filter and hands the picture on. A frame that arrives while one is being worked on
// replaces the waiting one, so a slow frame never builds up a delay.

#include "facetracker.h"
#include "girlfilter.h"

#include <QImage>
#include <QString>
#include <QVideoFrame>

#include <condition_variable>
#include <functional>
#include <mutex>
#include <string>
#include <thread>

struct PipelineSettings {
    QString filter = "girl"; // "none", "girl" or "test"
    Look look;
    bool mirror = true;
    QSize size{1920, 1080};
};

struct PipelineStats {
    std::string device = "loading", error, gpuProblem;
    bool gpu = false, face = false;
    double fps = 0, detectMs = 0, pointsMs = 0, trackMs = 0, filterMs = 0;
};

class Pipeline {
public:
    explicit Pipeline(std::string modelFolder);
    ~Pipeline();
    // Called on the worker thread with each finished picture (Format_RGB32).
    std::function<void(const QImage &)> onFrame;
    void setSettings(const PipelineSettings &settings);
    void push(const QVideoFrame &frame);
    PipelineStats stats() const;

private:
    void run();
    QImage work(const QVideoFrame &frame, const PipelineSettings &settings);

    std::string models;
    FaceTracker tracker;
    mutable std::mutex lock;
    std::condition_variable wake;
    QVideoFrame waiting;
    bool hasWaiting = false, stopping = false;
    PipelineSettings current;
    PipelineStats numbers;
    std::thread thread;
};

// The TEST filter's drawing: the 106 points, the face's outlines and box, and a panel that says
// where each step runs and what it costs.
void drawTest(QImage &frame, const FacePoints *points, const PipelineStats &stats, const TrackTimes &times,
              double girlMs);
