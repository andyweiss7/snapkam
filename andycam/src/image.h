#pragma once
// The few picture operations the filters need, on plain memory: no outside library.
// Pictures are 8-bit BGRA rows (what QImage::Format_RGB32 holds on a PC); masks are floats 0..1.

#include <cstdint>
#include <functional>
#include <vector>

struct Pt {
    float x = 0, y = 0;
};
inline Pt operator+(Pt a, Pt b) { return {a.x + b.x, a.y + b.y}; }
inline Pt operator-(Pt a, Pt b) { return {a.x - b.x, a.y - b.y}; }
inline Pt operator*(Pt a, float k) { return {a.x * k, a.y * k}; }
float distance(Pt a, Pt b);

// A BGRA picture that owns its pixels.
struct Image {
    int w = 0, h = 0;
    std::vector<uint8_t> px;
    Image() = default;
    Image(int width, int height) : w(width), h(height), px(size_t(width) * height * 4) {}
    uint8_t *row(int y) { return px.data() + size_t(y) * w * 4; }
    const uint8_t *row(int y) const { return px.data() + size_t(y) * w * 4; }
    bool empty() const { return w <= 0 || h <= 0; }
};

// A view of pixels owned elsewhere (a camera frame).
struct View {
    uint8_t *data = nullptr;
    int w = 0, h = 0, stride = 0; // stride in bytes
    uint8_t *row(int y) const { return data + size_t(y) * stride; }
};

struct Mask {
    int w = 0, h = 0;
    std::vector<float> v;
    Mask() = default;
    Mask(int width, int height) : w(width), h(height), v(size_t(width) * height, 0.f) {}
    float *row(int y) { return v.data() + size_t(y) * w; }
    const float *row(int y) const { return v.data() + size_t(y) * w; }
};

// The rectangle a mask touches (x1 <= x < x2); empty when it touches nothing.
struct Box {
    int x1 = 0, y1 = 0, x2 = 0, y2 = 0;
    bool empty() const { return x2 <= x1 || y2 <= y1; }
};

// Runs body(begin, end) over [0, count) on the processor's cores.
void parallelRows(int count, const std::function<void(int, int)> &body);

Image copyRegion(const View &frame, int x, int y, int w, int h);
void pasteRegion(const Image &part, const View &frame, int x, int y);
Image halfSize(const Image &src);
Image resized(const Image &src, int w, int h); // bilinear
// Reads `src` through `map` (destination -> source, x' = m0 x + m1 y + m2, y' = m3 x + m4 y + m5) into a
// planar float blob of 3 x h x w, red first, (value - mean) * scale; outside the picture is 0 before scaling.
void affineBlob(const View &src, const float map[6], int w, int h, float mean, float scale, float *out);

std::vector<Pt> convexHull(std::vector<Pt> points);
void fillPolygon(Mask &mask, const std::vector<Pt> &polygon, float value);
// A polygon mask feathered by a Gaussian of OpenCV-style kernel size `blur`; only the area
// near the polygons is worked on. `holes` are cut out before the feathering.
Mask softMask(int w, int h, const std::vector<std::vector<Pt>> &polygons, float blur,
              const std::vector<std::vector<Pt>> &holes = {});
void blurMask(Mask &mask, float sigma, Box area);
Box touched(const Mask &mask, float above = 0.004f);
void blurImage(Image &image, float sigma); // three box passes, close to a Gaussian

// Edge-keeping smoothing (a sparse bilateral filter: 25 samples 2 pixels apart).
Image smoothSkin(const Image &src, float colourSigma);
// Reads src at (x + fx, y + fy) for every pixel (bilinear, edges repeated).
Image remapped(const Image &src, const Mask &fx, const Mask &fy);

std::vector<Pt> ellipse(Pt centre, float rx, float ry, float degrees, int steps = 36);
