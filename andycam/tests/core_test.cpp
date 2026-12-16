// Runs the face tracker and the Girl filter on a picture: core_test MODELS IN.png OUT.png
#include "../src/facetracker.h"
#include "../src/girlfilter.h"

#include <QImage>
#include <chrono>
#include <cstdio>

int main(int argc, char **argv)
{
    if (argc < 4)
        return 2;
    QImage image = QImage(argv[2]).convertToFormat(QImage::Format_RGB32);
    FaceTracker tracker;
    std::string error;
    if (!tracker.load(argv[1], error)) {
        std::fprintf(stderr, "load: %s\n", error.c_str());
        return 1;
    }
    const View view{image.bits(), image.width(), image.height(), int(image.bytesPerLine())};
    TrackTimes times;
    auto face = tracker.track(view, &times);
    if (!face) {
        std::fprintf(stderr, "no face\n");
        return 1;
    }
    std::printf("device %s, detect %.1f ms, points %.1f ms\n", tracker.device().c_str(), times.detectMs, times.pointsMs);
    for (int i : {0, 1, 17, 72})
        std::printf("point %d: %.1f %.1f\n", i, (*face)[i].x, (*face)[i].y);
    QImage out = image.copy();
    const View outView{out.bits(), out.width(), out.height(), int(out.bytesPerLine())};
    applyGirl(outView, *face, Look{});
    const auto start = std::chrono::steady_clock::now();
    for (int i = 0; i < 10; ++i) {
        QImage again = image.copy();
        applyGirl(View{again.bits(), again.width(), again.height(), int(again.bytesPerLine())}, *face, Look{});
    }
    std::printf("girl %.1f ms\n", std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count() / 10);
    out.save(argv[3]);
    return 0;
}
