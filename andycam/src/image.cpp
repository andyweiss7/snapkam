#include "image.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <thread>

float distance(Pt a, Pt b)
{
    return std::hypot(a.x - b.x, a.y - b.y);
}

void parallelRows(int count, const std::function<void(int, int)> &body)
{
    const int cores = std::clamp(int(std::thread::hardware_concurrency()), 1, 8);
    const int parts = std::min(cores, std::max(1, count / 16));
    if (parts <= 1) {
        body(0, count);
        return;
    }
    std::vector<std::thread> threads;
    const int step = (count + parts - 1) / parts;
    for (int begin = step; begin < count; begin += step)
        threads.emplace_back(body, begin, std::min(count, begin + step));
    body(0, std::min(count, step));
    for (auto &thread : threads)
        thread.join();
}

Image copyRegion(const View &frame, int x, int y, int w, int h)
{
    Image out(w, h);
    for (int r = 0; r < h; ++r)
        std::memcpy(out.row(r), frame.row(y + r) + size_t(x) * 4, size_t(w) * 4);
    return out;
}

void pasteRegion(const Image &part, const View &frame, int x, int y)
{
    for (int r = 0; r < part.h; ++r)
        std::memcpy(frame.row(y + r) + size_t(x) * 4, part.row(r), size_t(part.w) * 4);
}

Image halfSize(const Image &src)
{
    Image out(std::max(1, src.w / 2), std::max(1, src.h / 2));
    parallelRows(out.h, [&](int begin, int end) {
        for (int y = begin; y < end; ++y) {
            const uint8_t *a = src.row(std::min(src.h - 1, y * 2)), *b = src.row(std::min(src.h - 1, y * 2 + 1));
            uint8_t *o = out.row(y);
            for (int x = 0; x < out.w; ++x) {
                const int i = std::min(src.w - 1, x * 2) * 4, j = std::min(src.w - 1, x * 2 + 1) * 4;
                for (int c = 0; c < 4; ++c)
                    o[x * 4 + c] = uint8_t((a[i + c] + a[j + c] + b[i + c] + b[j + c] + 2) / 4);
            }
        }
    });
    return out;
}

namespace {
inline void sampleBilinear(const Image &src, float x, float y, float out[4])
{
    x = std::clamp(x, 0.f, float(src.w - 1));
    y = std::clamp(y, 0.f, float(src.h - 1));
    const int x0 = int(x), y0 = int(y);
    const int x1 = std::min(x0 + 1, src.w - 1), y1 = std::min(y0 + 1, src.h - 1);
    const float fx = x - x0, fy = y - y0;
    const uint8_t *a = src.row(y0), *b = src.row(y1);
    for (int c = 0; c < 4; ++c) {
        const float top = a[x0 * 4 + c] + (a[x1 * 4 + c] - a[x0 * 4 + c]) * fx;
        const float bottom = b[x0 * 4 + c] + (b[x1 * 4 + c] - b[x0 * 4 + c]) * fx;
        out[c] = top + (bottom - top) * fy;
    }
}
} // namespace

Image resized(const Image &src, int w, int h)
{
    Image out(w, h);
    const float sx = float(src.w) / w, sy = float(src.h) / h;
    parallelRows(h, [&](int begin, int end) {
        float v[4];
        for (int y = begin; y < end; ++y) {
            uint8_t *o = out.row(y);
            for (int x = 0; x < w; ++x) {
                sampleBilinear(src, (x + 0.5f) * sx - 0.5f, (y + 0.5f) * sy - 0.5f, v);
                for (int c = 0; c < 4; ++c)
                    o[x * 4 + c] = uint8_t(v[c] + 0.5f);
            }
        }
    });
    return out;
}

void affineBlob(const View &src, const float m[6], int w, int h, float mean, float scale, float *out)
{
    const size_t plane = size_t(w) * h;
    parallelRows(h, [&](int begin, int end) {
        for (int y = begin; y < end; ++y)
            for (int x = 0; x < w; ++x) {
                const float sx = m[0] * x + m[1] * y + m[2], sy = m[3] * x + m[4] * y + m[5];
                float v[3] = {0, 0, 0}; // B, G, R
                if (sx >= 0 && sy >= 0 && sx <= src.w - 1 && sy <= src.h - 1) {
                    const int x0 = int(sx), y0 = int(sy);
                    const int x1 = std::min(x0 + 1, src.w - 1), y1 = std::min(y0 + 1, src.h - 1);
                    const float fx = sx - x0, fy = sy - y0;
                    const uint8_t *a = src.row(y0), *b = src.row(y1);
                    for (int c = 0; c < 3; ++c) {
                        const float top = a[x0 * 4 + c] + (a[x1 * 4 + c] - a[x0 * 4 + c]) * fx;
                        const float bottom = b[x0 * 4 + c] + (b[x1 * 4 + c] - b[x0 * 4 + c]) * fx;
                        v[c] = top + (bottom - top) * fy;
                    }
                }
                const size_t at = size_t(y) * w + x;
                out[at] = (v[2] - mean) * scale;             // red
                out[plane + at] = (v[1] - mean) * scale;     // green
                out[2 * plane + at] = (v[0] - mean) * scale; // blue
            }
    });
}

std::vector<Pt> convexHull(std::vector<Pt> p)
{
    if (p.size() < 3)
        return p;
    std::sort(p.begin(), p.end(), [](Pt a, Pt b) { return a.x < b.x || (a.x == b.x && a.y < b.y); });
    auto cross = [](Pt o, Pt a, Pt b) { return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x); };
    std::vector<Pt> hull(2 * p.size());
    size_t k = 0;
    for (size_t i = 0; i < p.size(); ++i) {
        while (k >= 2 && cross(hull[k - 2], hull[k - 1], p[i]) <= 0)
            --k;
        hull[k++] = p[i];
    }
    for (size_t i = p.size() - 1, t = k + 1; i > 0; --i) {
        while (k >= t && cross(hull[k - 2], hull[k - 1], p[i - 1]) <= 0)
            --k;
        hull[k++] = p[i - 1];
    }
    hull.resize(k - 1);
    return hull;
}

void fillPolygon(Mask &mask, const std::vector<Pt> &poly, float value)
{
    if (poly.size() < 3)
        return;
    float top = poly[0].y, bottom = poly[0].y;
    for (const Pt &p : poly) {
        top = std::min(top, p.y);
        bottom = std::max(bottom, p.y);
    }
    const int y1 = std::max(0, int(std::floor(top))), y2 = std::min(mask.h - 1, int(std::ceil(bottom)));
    std::vector<float> crossings;
    for (int y = y1; y <= y2; ++y) {
        const float cy = y + 0.5f;
        crossings.clear();
        for (size_t i = 0, j = poly.size() - 1; i < poly.size(); j = i++) {
            const Pt a = poly[i], b = poly[j];
            if ((a.y <= cy) != (b.y <= cy))
                crossings.push_back(a.x + (cy - a.y) / (b.y - a.y) * (b.x - a.x));
        }
        std::sort(crossings.begin(), crossings.end());
        float *row = mask.row(y);
        for (size_t i = 0; i + 1 < crossings.size(); i += 2) {
            const int xa = std::max(0, int(std::ceil(crossings[i] - 0.5f)));
            const int xb = std::min(mask.w - 1, int(std::floor(crossings[i + 1] - 0.5f)));
            for (int x = xa; x <= xb; ++x)
                row[x] = value;
        }
    }
}

namespace {
// One box blur pass along rows (horizontal) or columns, inside `area`.
void boxPass(Mask &m, int radius, Box a, bool horizontal)
{
    if (radius < 1)
        return;
    const int lines = horizontal ? a.y2 - a.y1 : a.x2 - a.x1;
    const int length = horizontal ? a.x2 - a.x1 : a.y2 - a.y1;
    parallelRows(lines, [&](int begin, int end) {
        std::vector<float> line(static_cast<size_t>(length)), sums(static_cast<size_t>(length) + 1);
        for (int l = begin; l < end; ++l) {
            for (int i = 0; i < length; ++i)
                line[i] = horizontal ? m.row(a.y1 + l)[a.x1 + i] : m.row(a.y1 + i)[a.x1 + l];
            sums[0] = 0;
            for (int i = 0; i < length; ++i)
                sums[i + 1] = sums[i] + line[i];
            for (int i = 0; i < length; ++i) {
                const int lo = std::max(0, i - radius), hi = std::min(length, i + radius + 1);
                // Outside the area counts as 0, like the zeros around a mask.
                const float value = (sums[hi] - sums[lo]) / float(2 * radius + 1);
                if (horizontal)
                    m.row(a.y1 + l)[a.x1 + i] = value;
                else
                    m.row(a.y1 + i)[a.x1 + l] = value;
            }
        }
    });
}
} // namespace

void blurMask(Mask &mask, float sigma, Box area)
{
    if (sigma < 0.5f || area.empty())
        return;
    // Three box blurs of this width come close to a Gaussian of `sigma`.
    const int radius = std::max(1, int(std::round((std::sqrt(4.f * sigma * sigma + 1.f) - 1.f) / 2.f)));
    for (int pass = 0; pass < 3; ++pass) {
        boxPass(mask, radius, area, true);
        boxPass(mask, radius, area, false);
    }
}

Mask softMask(int w, int h, const std::vector<std::vector<Pt>> &polygons, float blur,
              const std::vector<std::vector<Pt>> &holes)
{
    Mask mask(w, h);
    float x1 = 1e9f, y1 = 1e9f, x2 = -1e9f, y2 = -1e9f;
    for (const auto &poly : polygons) {
        fillPolygon(mask, poly, 1.f);
        for (const Pt &p : poly) {
            x1 = std::min(x1, p.x), y1 = std::min(y1, p.y);
            x2 = std::max(x2, p.x), y2 = std::max(y2, p.y);
        }
    }
    for (const auto &poly : holes)
        fillPolygon(mask, poly, 0.f);
    const float sigma = 0.3f * ((std::max(blur, 1.f) - 1.f) * 0.5f - 1.f) + 0.8f; // OpenCV's for a kernel size
    const int margin = int(sigma * 3) + 2;
    const Box area{std::max(0, int(x1) - margin), std::max(0, int(y1) - margin), std::min(w, int(x2) + margin + 1),
                   std::min(h, int(y2) + margin + 1)};
    blurMask(mask, sigma, area);
    return mask;
}

Box touched(const Mask &m, float above)
{
    Box b{m.w, m.h, 0, 0};
    for (int y = 0; y < m.h; ++y) {
        const float *row = m.row(y);
        for (int x = 0; x < m.w; ++x)
            if (row[x] > above) {
                b.x1 = std::min(b.x1, x), b.x2 = std::max(b.x2, x + 1);
                b.y1 = std::min(b.y1, y), b.y2 = std::max(b.y2, y + 1);
            }
    }
    return b;
}

void blurImage(Image &image, float sigma)
{
    // Each colour as its own mask: simple, and the pictures blurred here are small.
    for (int c = 0; c < 3; ++c) {
        Mask m(image.w, image.h);
        for (int y = 0; y < image.h; ++y)
            for (int x = 0; x < image.w; ++x)
                m.row(y)[x] = image.row(y)[x * 4 + c];
        // Edges repeat rather than fade to black: pad by blurring the inside only, then fix the rim.
        Mask ones(image.w, image.h);
        std::fill(ones.v.begin(), ones.v.end(), 1.f);
        blurMask(m, sigma, {0, 0, image.w, image.h});
        blurMask(ones, sigma, {0, 0, image.w, image.h});
        for (int y = 0; y < image.h; ++y)
            for (int x = 0; x < image.w; ++x)
                image.row(y)[x * 4 + c] = uint8_t(std::clamp(m.row(y)[x] / std::max(ones.row(y)[x], 1e-3f), 0.f, 255.f));
    }
}

Image smoothSkin(const Image &src, float colourSigma)
{
    Image out(src.w, src.h);
    float colourWeight[766];
    for (int d = 0; d < 766; ++d)
        colourWeight[d] = std::exp(-float(d * d) / (2.f * colourSigma * colourSigma * 3.f));
    float spaceWeight[25];
    for (int j = 0, i = 0; j < 5; ++j)
        for (int k = 0; k < 5; ++k, ++i) {
            const float dx = (k - 2) * 2.f, dy = (j - 2) * 2.f;
            spaceWeight[i] = std::exp(-(dx * dx + dy * dy) / (2.f * 3.5f * 3.5f));
        }
    parallelRows(src.h, [&](int begin, int end) {
        for (int y = begin; y < end; ++y) {
            const uint8_t *centreRow = src.row(y);
            uint8_t *o = out.row(y);
            for (int x = 0; x < src.w; ++x) {
                const uint8_t *c0 = centreRow + x * 4;
                float sum[3] = {0, 0, 0}, total = 0;
                for (int j = 0, i = 0; j < 5; ++j) {
                    const uint8_t *r = src.row(std::clamp(y + (j - 2) * 2, 0, src.h - 1));
                    for (int k = 0; k < 5; ++k, ++i) {
                        const uint8_t *p = r + std::clamp(x + (k - 2) * 2, 0, src.w - 1) * 4;
                        const int d = std::abs(p[0] - c0[0]) + std::abs(p[1] - c0[1]) + std::abs(p[2] - c0[2]);
                        const float wgt = spaceWeight[i] * colourWeight[d];
                        sum[0] += p[0] * wgt, sum[1] += p[1] * wgt, sum[2] += p[2] * wgt;
                        total += wgt;
                    }
                }
                for (int c = 0; c < 3; ++c)
                    o[x * 4 + c] = uint8_t(sum[c] / total + 0.5f);
                o[x * 4 + 3] = 255;
            }
        }
    });
    return out;
}

Image remapped(const Image &src, const Mask &fx, const Mask &fy)
{
    Image out(src.w, src.h);
    parallelRows(src.h, [&](int begin, int end) {
        float v[4];
        for (int y = begin; y < end; ++y) {
            uint8_t *o = out.row(y);
            const float *dx = fx.row(y), *dy = fy.row(y);
            for (int x = 0; x < src.w; ++x) {
                sampleBilinear(src, x + dx[x], y + dy[x], v);
                for (int c = 0; c < 4; ++c)
                    o[x * 4 + c] = uint8_t(v[c] + 0.5f);
            }
        }
    });
    return out;
}

std::vector<Pt> ellipse(Pt c, float rx, float ry, float degrees, int steps)
{
    std::vector<Pt> out;
    const float a = degrees * 3.14159265f / 180.f, ca = std::cos(a), sa = std::sin(a);
    for (int i = 0; i < steps; ++i) {
        const float t = 2.f * 3.14159265f * i / steps;
        const float x = rx * std::cos(t), y = ry * std::sin(t);
        out.push_back({c.x + x * ca - y * sa, c.y + x * sa + y * ca});
    }
    return out;
}
