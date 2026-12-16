#include "pipeline.h"
#include "cameraframe.h"

#include <QPainter>
#include <QPainterPath>

#include <algorithm>
#include <chrono>
#include <cmath>

namespace {
using Clock = std::chrono::steady_clock;

double msSince(Clock::time_point start)
{
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}

// Smooths a number shown to people, so that it can be read.
void ease(double &shown, double value) { shown = shown <= 0 ? value : shown * 0.9 + value * 0.1; }

const int CONTOUR[] = {1, 9, 10, 11, 12, 13, 14, 15, 16, 2, 3, 4, 5, 6, 7, 8, 0,
                       24, 23, 22, 21, 20, 19, 18, 32, 31, 30, 29, 28, 27, 26, 25, 17};
const int BROW_L[] = {43, 48, 49, 51, 50, 46, 47, 45, 44};
const int BROW_R[] = {102, 103, 104, 105, 101, 100, 99, 98, 97};
const int LIPS_OUT[] = {52, 64, 63, 71, 67, 68, 61, 58, 59, 53, 56, 55};
const int LIPS_IN[] = {65, 66, 62, 70, 69, 57, 60, 54};

template <size_t N>
QPainterPath line(const FacePoints &p, const int (&index)[N], bool closed)
{
    QPainterPath path(QPointF(p[index[0]].x, p[index[0]].y));
    for (size_t k = 1; k < N; ++k)
        path.lineTo(p[index[k]].x, p[index[k]].y);
    if (closed)
        path.closeSubpath();
    return path;
}

QPainterPath hull(const FacePoints &p, int from, int to)
{
    std::vector<Pt> some(p.begin() + from, p.begin() + to);
    const auto outline = convexHull(some);
    QPainterPath path;
    for (size_t k = 0; k < outline.size(); ++k)
        k ? path.lineTo(outline[k].x, outline[k].y) : path.moveTo(outline[k].x, outline[k].y);
    path.closeSubpath();
    return path;
}
} // namespace

Pipeline::Pipeline(std::string modelFolder) : models(std::move(modelFolder))
{
    thread = std::thread([this] { run(); });
}

Pipeline::~Pipeline()
{
    {
        std::lock_guard<std::mutex> hold(lock);
        stopping = true;
    }
    wake.notify_all();
    thread.join();
}

void Pipeline::setSettings(const PipelineSettings &settings)
{
    std::lock_guard<std::mutex> hold(lock);
    current = settings;
}

void Pipeline::push(const QVideoFrame &frame)
{
    {
        std::lock_guard<std::mutex> hold(lock);
        waiting = frame;
        hasWaiting = true;
    }
    wake.notify_one();
}

PipelineStats Pipeline::stats() const
{
    std::lock_guard<std::mutex> hold(lock);
    return numbers;
}

void Pipeline::run()
{
    // The models are opened here, not in the window's thread: DirectML takes a moment to start.
    std::string error;
    const bool loaded = tracker.load(models, error);
    {
        std::lock_guard<std::mutex> hold(lock);
        numbers.device = loaded ? tracker.device() : "none";
        numbers.gpu = loaded && tracker.gpu();
        numbers.error = loaded ? std::string() : error;
        numbers.gpuProblem = tracker.gpuProblem();
    }
    auto last = Clock::now();
    for (;;) {
        QVideoFrame frame;
        PipelineSettings settings;
        {
            std::unique_lock<std::mutex> hold(lock);
            wake.wait(hold, [this] { return stopping || hasWaiting; });
            if (stopping)
                return;
            frame = std::move(waiting);
            waiting = {};
            hasWaiting = false;
            settings = current;
        }
        QImage picture = work(frame, settings);
        if (picture.isNull())
            continue;
        const double gap = msSince(last);
        last = Clock::now();
        {
            std::lock_guard<std::mutex> hold(lock);
            if (gap > 0)
                ease(numbers.fps, 1000.0 / gap);
        }
        if (onFrame)
            onFrame(picture);
    }
}

QImage Pipeline::work(const QVideoFrame &frame, const PipelineSettings &settings)
{
    QImage picture = cameraFrameImage(frame, settings.size, settings.mirror);
    if (picture.isNull())
        return {};
    // BGRA in memory, what the filters work on.
    picture = std::move(picture).convertToFormat(QImage::Format_RGB32);
    if (settings.filter == "none" || !tracker.ready())
        return picture;

    const View view{picture.bits(), picture.width(), picture.height(), int(picture.bytesPerLine())};
    TrackTimes times;
    const auto trackStart = Clock::now();
    const auto points = tracker.track(view, &times);
    const double trackMs = msSince(trackStart);

    double girlMs = 0;
    if (points) {
        const auto start = Clock::now();
        applyGirl(view, *points, settings.look);
        girlMs = msSince(start);
    }
    PipelineStats seen;
    {
        std::lock_guard<std::mutex> hold(lock);
        ease(numbers.trackMs, trackMs);
        ease(numbers.pointsMs, times.pointsMs);
        if (times.detected)
            ease(numbers.detectMs, times.detectMs);
        if (points)
            ease(numbers.filterMs, girlMs);
        numbers.face = points.has_value();
        seen = numbers;
    }
    if (settings.filter == "test")
        drawTest(picture, points ? &*points : nullptr, seen, times, girlMs);
    return picture;
}

void drawTest(QImage &frame, const FacePoints *points, const PipelineStats &stats, const TrackTimes &, double)
{
    QPainter paint(&frame);
    paint.setRenderHint(QPainter::Antialiasing);
    const double unit = frame.height() / 1080.0; // sizes follow the picture: same look at 720p
    const QColor good("#34d399"), bad("#ef4444"), violet("#8b5cf6"), pink("#ec4899");

    if (points) {
        const FacePoints &p = *points;
        float x1 = 1e9f, y1 = 1e9f, x2 = -1e9f, y2 = -1e9f;
        for (const Pt &q : p) {
            x1 = std::min(x1, q.x), y1 = std::min(y1, q.y);
            x2 = std::max(x2, q.x), y2 = std::max(y2, q.y);
        }
        paint.setBrush(Qt::NoBrush);
        paint.setPen(QPen(QColor(255, 255, 255, 110), 2 * unit, Qt::DashLine));
        paint.drawRect(QRectF(x1, y1, x2 - x1, y2 - y1).adjusted(-12 * unit, -12 * unit, 12 * unit, 12 * unit));
        QPen outline(violet, 2.5 * unit);
        paint.setPen(outline);
        paint.drawPath(line(p, CONTOUR, false));
        paint.drawPath(line(p, BROW_L, false));
        paint.drawPath(line(p, BROW_R, false));
        outline.setColor(pink);
        paint.setPen(outline);
        paint.drawPath(hull(p, 33, 43));
        paint.drawPath(hull(p, 87, 97));
        paint.drawPath(line(p, LIPS_OUT, true));
        paint.drawPath(line(p, LIPS_IN, true));
        paint.setPen(Qt::NoPen);
        paint.setBrush(QColor("#fbbf24"));
        for (const Pt &q : p)
            paint.drawEllipse(QPointF(q.x, q.y), 3 * unit, 3 * unit);
    }

    // The panel
    struct Row {
        QString label, value;
        QColor colour;
    };
    const QColor ink("#f4f5f8"), quiet("#9aa1b0");
    std::vector<Row> rows;
    if (!stats.error.empty()) {
        rows.push_back({"Face tracking", "NOT LOADED", bad});
        rows.push_back({"", QString::fromStdString(stats.error).left(60), quiet});
    } else {
        rows.push_back({"Face tracking", QString::fromStdString(stats.device), stats.gpu ? good : bad});
        if (!stats.gpu)
            rows.push_back({"", QString::fromStdString(stats.gpuProblem.empty() ? "Not on the graphics card" : stats.gpuProblem).left(70), bad});
        rows.push_back({"Face", stats.face ? "found · 106 points" : "none", stats.face ? good : bad});
        rows.push_back({"Find face (every 15 frames)", QString::number(stats.detectMs, 'f', 1) + " ms", ink});
        rows.push_back({"106 points (every frame)", QString::number(stats.pointsMs, 'f', 1) + " ms", ink});
        rows.push_back({"Girl drawing (processor, " + QString::number(std::max(1u, std::min(8u, std::thread::hardware_concurrency()))) + " threads)",
                        QString::number(stats.filterMs, 'f', 1) + " ms", ink});
    }
    rows.push_back({"Frames", QString::number(stats.fps, 'f', 1) + " fps · " + QString::number(frame.width()) + " × " +
                                  QString::number(frame.height()), stats.fps >= 28 || stats.fps == 0 ? ink : QColor("#fbbf24")});

    QFont font = paint.font();
    font.setPixelSize(int(20 * unit));
    QFont bold = font;
    bold.setBold(true);
    const double pad = 18 * unit, lineH = 30 * unit;
    const double w = 640 * unit, h = pad * 2 + lineH * (rows.size() + 1);
    const QRectF box(24 * unit, 24 * unit, w, h);
    paint.setPen(Qt::NoPen);
    paint.setBrush(QColor(7, 8, 11, 205));
    paint.drawRoundedRect(box, 14 * unit, 14 * unit);
    paint.setFont(bold);
    paint.setPen(pink);
    paint.drawText(QRectF(box.x() + pad, box.y() + pad, w - pad * 2, lineH), Qt::AlignLeft | Qt::AlignVCenter,
                   "ANDY Cam · TEST");
    for (size_t k = 0; k < rows.size(); ++k) {
        const QRectF r(box.x() + pad, box.y() + pad + lineH * (k + 1), w - pad * 2, lineH);
        paint.setFont(font);
        paint.setPen(quiet);
        paint.drawText(r, Qt::AlignLeft | Qt::AlignVCenter, rows[k].label);
        paint.setFont(bold);
        paint.setPen(rows[k].colour);
        paint.drawText(r, (rows[k].label.isEmpty() ? Qt::AlignLeft : Qt::AlignRight) | Qt::AlignVCenter, rows[k].value);
    }
}
