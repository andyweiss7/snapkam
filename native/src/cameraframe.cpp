#include "cameraframe.h"

#include <QVideoFrameFormat>

#include <algorithm>
#include <cmath>
#include <vector>

namespace {
enum class Layout { None, NV12, NV21, YUYV, UYVY, I420, YV12 };

Layout layoutOf(int format)
{
    switch (QVideoFrameFormat::PixelFormat(format)) {
    case QVideoFrameFormat::Format_NV12: return Layout::NV12;
    case QVideoFrameFormat::Format_NV21: return Layout::NV21;
    case QVideoFrameFormat::Format_YUYV: return Layout::YUYV;
    case QVideoFrameFormat::Format_UYVY: return Layout::UYVY;
    case QVideoFrameFormat::Format_YUV420P: return Layout::I420;
    case QVideoFrameFormat::Format_YV12: return Layout::YV12;
    default: return Layout::None;
    }
}

// The part of the source that fills `size` once scaled: the middle, cut to the target's shape.
QRect fillCrop(QSize source, QSize size)
{
    const qint64 wide = qint64(source.width()) * size.height(), tall = qint64(source.height()) * size.width();
    if (wide > tall) {
        const int width = int(tall / size.height());
        return {(source.width() - width) / 2, 0, width, source.height()};
    }
    const int height = int(wide / size.width());
    return {0, (source.height() - height) / 2, source.width(), height};
}
} // namespace

namespace {
// Lookup tables for one colour standard: luma and each chroma part's share, in 16.16 fixed
// point, and a clamp to 0..255 over the whole reachable range.
struct YuvTables {
    int y[256], rv[256], gu[256], gv[256], bu[256];
    uchar clamp[1024 + 512];
    YuvTables(bool bt709, bool fullRange)
    {
        const double yScale = fullRange ? 1.0 : 255.0 / 219.0, cScale = fullRange ? 1.0 : 255.0 / 224.0;
        const double kr = bt709 ? 0.2126 : 0.299, kb = bt709 ? 0.0722 : 0.114, kg = 1 - kr - kb;
        const int yOff = fullRange ? 0 : 16;
        for (int i = 0; i < 256; ++i) {
            const double c = (i - 128) * cScale;
            y[i] = int(std::lround((i - yOff) * yScale * 65536)) + 32768 + (512 << 16);
            rv[i] = int(std::lround(2 * (1 - kr) * c * 65536));
            bu[i] = int(std::lround(2 * (1 - kb) * c * 65536));
            gu[i] = int(std::lround(2 * (1 - kb) * kb / kg * c * 65536));
            gv[i] = int(std::lround(2 * (1 - kr) * kr / kg * c * 65536));
        }
        for (int i = 0; i < 1024 + 512; ++i)
            clamp[i] = uchar(std::clamp(i - 512, 0, 255));
    }
};

const YuvTables &tablesFor(bool bt709, bool fullRange)
{
    static const YuvTables all[4] = {{false, false}, {false, true}, {true, false}, {true, true}};
    return all[(bt709 ? 2 : 0) + (fullRange ? 1 : 0)];
}

// Every sum of a luma and chroma entry lands inside the clamp table (it is offset by 512 and
// the extremes reach about -290 and +1060), so no bounds check is needed per pixel.
inline int clampIndex(int value) { return value >> 16; }

// One output row. L: the layout; N: the block of luma averaged per pixel (1, 2 or more).
template <Layout L, int N>
void convertRow(uchar *out, int width, const uchar *const planes[3], const int strides[3], int top, int middle,
                const int *columns, const YuvTables &t, int n)
{
    const int blockN = N > 0 ? N : n;
    const int area = blockN * blockN;
    const uchar *luma[4];
    for (int j = 0; j < blockN; ++j)
        luma[j] = planes[0] + qsizetype(strides[0]) * (top + j);
    const uchar *chroma1 = nullptr, *chroma2 = nullptr;
    if constexpr (L == Layout::NV12 || L == Layout::NV21) {
        chroma1 = planes[1] + qsizetype(strides[1]) * (middle / 2);
    } else if constexpr (L == Layout::I420 || L == Layout::YV12) {
        chroma1 = planes[1] + qsizetype(strides[1]) * (middle / 2);
        chroma2 = planes[2] + qsizetype(strides[2]) * (middle / 2);
    } else {
        chroma1 = planes[0] + qsizetype(strides[0]) * middle;
    }
    constexpr int step = L == Layout::YUYV || L == Layout::UYVY ? 2 : 1;
    constexpr int at = L == Layout::UYVY ? 1 : 0;
    for (int x = 0; x < width; ++x) {
        const int left = columns[x];
        const int cx = left + blockN / 2;
        int sum = 0;
        if constexpr (N == 1) {
            sum = luma[0][left * step + at];
        } else if constexpr (N == 2) {
            sum = luma[0][left * step + at] + luma[0][(left + 1) * step + at] + luma[1][left * step + at] +
                  luma[1][(left + 1) * step + at];
        } else {
            for (int j = 0; j < blockN; ++j)
                for (int i = 0; i < blockN; ++i)
                    sum += luma[j][(left + i) * step + at];
        }
        const int yv = N == 1 ? sum : N == 2 ? (sum + 2) >> 2 : (sum + area / 2) / area;
        int u, v;
        if constexpr (L == Layout::NV12) {
            u = chroma1[(cx >> 1) * 2];
            v = chroma1[(cx >> 1) * 2 + 1];
        } else if constexpr (L == Layout::NV21) {
            v = chroma1[(cx >> 1) * 2];
            u = chroma1[(cx >> 1) * 2 + 1];
        } else if constexpr (L == Layout::I420) {
            u = chroma1[cx >> 1];
            v = chroma2[cx >> 1];
        } else if constexpr (L == Layout::YV12) {
            v = chroma1[cx >> 1];
            u = chroma2[cx >> 1];
        } else if constexpr (L == Layout::YUYV) {
            u = chroma1[(cx >> 1) * 4 + 1];
            v = chroma1[(cx >> 1) * 4 + 3];
        } else {
            u = chroma1[(cx >> 1) * 4];
            v = chroma1[(cx >> 1) * 4 + 2];
        }
        const int base = t.y[yv];
        out[0] = t.clamp[clampIndex(base + t.rv[v])];
        out[1] = t.clamp[clampIndex(base - t.gu[u] - t.gv[v])];
        out[2] = t.clamp[clampIndex(base + t.bu[u])];
        out[3] = 255;
        out += 4;
    }
}

template <Layout L>
void convertRows(QImage &image, const uchar *const planes[3], const int strides[3], const std::vector<int> &tops,
                 const std::vector<int> &middles, const std::vector<int> &columns, const YuvTables &t, int n)
{
    const int width = image.width();
    for (int y = 0; y < image.height(); ++y) {
        uchar *out = image.scanLine(y);
        if (n == 1)
            convertRow<L, 1>(out, width, planes, strides, tops[y], middles[y], columns.data(), t, n);
        else if (n == 2)
            convertRow<L, 2>(out, width, planes, strides, tops[y], middles[y], columns.data(), t, n);
        else
            convertRow<L, 0>(out, width, planes, strides, tops[y], middles[y], columns.data(), t, n);
    }
}
} // namespace

QImage convertYuvFrame(int format, QSize source, const uchar *const planes[3], const int strides[3], QSize size,
                       bool mirror, bool bt709, bool fullRange)
{
    const Layout layout = layoutOf(format);
    if (layout == Layout::None || source.width() < 2 || source.height() < 2 || size.isEmpty() || !planes[0])
        return {};
    const QRect crop = fillCrop(source, size);
    if (crop.width() < 1 || crop.height() < 1)
        return {};
    // Each output pixel averages an n×n block of luma around its place (n is the scale, rounded),
    // so that a 1080p picture brought to 720p does not shimmer; colour comes from the block's middle.
    const double scaleX = double(crop.width()) / size.width(), scaleY = double(crop.height()) / size.height();
    const int n = std::clamp(int(std::lround(std::max(scaleX, scaleY))), 1, 4);
    if (source.width() < n || source.height() < n)
        return {};
    std::vector<int> columns(size.width()), tops(size.height()), middles(size.height());
    for (int x = 0; x < size.width(); ++x) {
        const int out = mirror ? size.width() - 1 - x : x;
        const double centre = crop.x() + (out + 0.5) * scaleX;
        // Even starts keep a block's chroma pair together; the last column stays inside the picture.
        columns[x] = std::clamp(int(std::floor(centre - n / 2.0 + 0.5)), 0, source.width() - n);
    }
    for (int y = 0; y < size.height(); ++y) {
        const double centre = crop.y() + (y + 0.5) * scaleY;
        tops[y] = std::clamp(int(std::floor(centre - n / 2.0 + 0.5)), 0, source.height() - n);
        middles[y] = std::min(tops[y] + n / 2, source.height() - 1);
    }
    QImage image(size, QImage::Format_RGBA8888);
    if (image.isNull())
        return {};
    const YuvTables &t = tablesFor(bt709, fullRange);
    switch (layout) {
    case Layout::NV12: convertRows<Layout::NV12>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::NV21: convertRows<Layout::NV21>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::YUYV: convertRows<Layout::YUYV>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::UYVY: convertRows<Layout::UYVY>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::I420: convertRows<Layout::I420>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::YV12: convertRows<Layout::YV12>(image, planes, strides, tops, middles, columns, t, n); break;
    case Layout::None: return {};
    }
    return image;
}

QImage cameraFrameImage(const QVideoFrame &given, QSize size, bool mirror)
{
    QVideoFrame frame = given;
    const QVideoFrameFormat format = frame.surfaceFormat();
    if (layoutOf(format.pixelFormat()) != Layout::None && frame.map(QVideoFrame::ReadOnly)) {
        const uchar *planes[3] = {frame.bits(0), frame.planeCount() > 1 ? frame.bits(1) : nullptr,
                                  frame.planeCount() > 2 ? frame.bits(2) : nullptr};
        const int strides[3] = {frame.bytesPerLine(0), frame.planeCount() > 1 ? frame.bytesPerLine(1) : 0,
                                frame.planeCount() > 2 ? frame.bytesPerLine(2) : 0};
        const Layout layout = layoutOf(format.pixelFormat());
        const bool planesThere = layout == Layout::YUYV || layout == Layout::UYVY ? planes[0] != nullptr
                                 : layout == Layout::NV12 || layout == Layout::NV21 ? planes[1] != nullptr
                                                                                    : planes[1] && planes[2];
        QImage image;
        if (planesThere) {
            // HD cameras use BT.709 unless they say otherwise; smaller ones BT.601.
            const auto space = format.colorSpace();
            const bool bt709 = space == QVideoFrameFormat::ColorSpace_BT709 ||
                               (space == QVideoFrameFormat::ColorSpace_Undefined && frame.height() >= 720);
            const bool fullRange = format.colorRange() == QVideoFrameFormat::ColorRange_Full;
            image = convertYuvFrame(format.pixelFormat(), frame.size(), planes, strides, size, mirror, bt709, fullRange);
        }
        frame.unmap();
        if (!image.isNull())
            return image;
    }
    // Anything else (RGB, MJPEG, frames on the GPU): Qt converts, then one scale to the target.
    QImage image = frame.toImage();
    if (image.isNull())
        return {};
    const QRect crop = fillCrop(image.size(), size);
    image = image.copy(crop);
    if (image.size() != size)
        image = image.scaled(size, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    if (mirror)
        image = image.flipped(Qt::Horizontal);
    return image.convertToFormat(QImage::Format_RGBA8888);
}
