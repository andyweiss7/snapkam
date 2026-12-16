#pragma once

#include <QImage>
#include <QSize>
#include <QVideoFrame>

// A camera frame as an RGBA8888 picture of `size`, cropped to fill it (centred) and, with
// `mirror`, flipped left to right. YUV frames (NV12, NV21, YUYV, UYVY, I420, YV12), which is
// what capture cards such as the Cam Link send, are converted and scaled down in one pass
// over the mapped planes: no full-size RGB copy is made. Other formats go through Qt.
QImage cameraFrameImage(const QVideoFrame &frame, QSize size, bool mirror);

// The same for planes already in memory (the tests use it). `format` is a
// QVideoFrameFormat::PixelFormat; planes and strides as QVideoFrame maps them.
QImage convertYuvFrame(int format, QSize source, const uchar *const planes[3], const int strides[3], QSize size,
                       bool mirror, bool bt709, bool fullRange);
