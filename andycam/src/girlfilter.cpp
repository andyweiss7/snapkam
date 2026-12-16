#include "girlfilter.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace {
// The 106 points (InsightFace 2d106det), in drawing order.
const int CONTOUR[] = {1, 9, 10, 11, 12, 13, 14, 15, 16, 2, 3, 4, 5, 6, 7, 8, 0,
                       24, 23, 22, 21, 20, 19, 18, 32, 31, 30, 29, 28, 27, 26, 25, 17};
const int BROW_L[] = {43, 48, 49, 51, 50, 46, 47, 45, 44};
const int BROW_R[] = {102, 103, 104, 105, 101, 100, 99, 98, 97};
const int NOSE_WINGS[] = {76, 77, 78, 79, 82, 83, 84, 85};
const int LIPS_OUT[] = {52, 64, 63, 71, 67, 68, 61, 58, 59, 53, 56, 55};
const int LIPS_IN[] = {65, 66, 62, 70, 69, 57, 60, 54};
constexpr int CHIN = 0;

using Points = std::vector<Pt>;

template <size_t N>
Points pick(const Points &p, const int (&index)[N])
{
    Points out;
    for (int i : index)
        out.push_back(p[size_t(i)]);
    return out;
}
Points pick(const Points &p, std::initializer_list<int> index)
{
    Points out;
    for (int i : index)
        out.push_back(p[size_t(i)]);
    return out;
}
Points range(const Points &p, int from, int to) // [from, to)
{
    return Points(p.begin() + from, p.begin() + to);
}
Pt mean(const Points &p)
{
    Pt sum;
    for (const Pt &q : p)
        sum = sum + q;
    return sum * (1.f / float(p.size()));
}

std::vector<int> mouthIndex()
{
    std::vector<int> m(std::begin(LIPS_OUT), std::end(LIPS_OUT));
    m.insert(m.end(), std::begin(LIPS_IN), std::end(LIPS_IN));
    return m;
}

// ---- shape: moved points, and a smooth displacement in between (Gaussian RBF) ----
Points targets(const Points &p, float a)
{
    Points q = p;
    const float faceW = distance(p[1], p[17]);
    const float midX = (p[72].x + p[80].x + p[CHIN].x) / 3;
    // Jaw and chin: the lower contour comes in towards the middle; the chin comes up a little.
    for (int rank = 0; rank < 33; ++rank) {
        const int i = CONTOUR[rank];
        const float t = std::abs(rank - 16) / 16.f; // 0 at the chin, 1 at the temples
        const float pull = t < 0.95f ? 0.10f * a * std::sin(3.14159265f * std::min(1.f, (1 - t) * 1.3f)) : 0.f;
        q[i].x += (midX - p[i].x) * pull;
    }
    q[CHIN].y -= 0.025f * faceW * a;
    // Eyes: bigger, about their centres.
    for (int first : {33, 87}) {
        const Pt c = mean(range(p, first, first + 10));
        for (int i = first; i < first + 10; ++i)
            q[i] = c + (p[i] - c) * (1 + 0.16f * a);
    }
    // Nose: narrower wings.
    const float noseX = (p[72].x + p[73].x + p[74].x + p[80].x) / 4;
    for (int i : NOSE_WINGS)
        q[i].x += (noseX - p[i].x) * 0.18f * a;
    // Lips: fuller, mostly up and down.
    const std::vector<int> mouth = mouthIndex();
    Points lips;
    for (int i : mouth)
        lips.push_back(p[i]);
    const Pt c = mean(lips);
    for (int i : mouth) {
        q[i].y = c.y + (p[i].y - c.y) * (1 + 0.14f * a);
        q[i].x = c.x + (p[i].x - c.x) * (1 - 0.03f * a);
    }
    // Brows: a little higher, the outer ends most (a gentle arch).
    for (const int *brow : {BROW_L, BROW_R})
        for (int k = 0; k < 9; ++k) {
            const int i = brow[k];
            const float lift = 0.025f + 0.02f * (distance(p[i], p[72]) / faceW);
            q[i].y -= lift * faceW * a;
        }
    return q;
}

// Solves A x = b (n x n, two right-hand sides) by Gaussian elimination with pivoting.
void solve(std::vector<double> &A, std::vector<double> &b, int n)
{
    for (int col = 0; col < n; ++col) {
        int pivot = col;
        for (int r = col + 1; r < n; ++r)
            if (std::abs(A[r * n + col]) > std::abs(A[pivot * n + col]))
                pivot = r;
        if (pivot != col) {
            for (int k = 0; k < n; ++k)
                std::swap(A[col * n + k], A[pivot * n + k]);
            std::swap(b[col * 2], b[pivot * 2]);
            std::swap(b[col * 2 + 1], b[pivot * 2 + 1]);
        }
        const double d = A[col * n + col];
        if (std::abs(d) < 1e-12)
            continue;
        for (int r = col + 1; r < n; ++r) {
            const double f = A[r * n + col] / d;
            if (f == 0)
                continue;
            for (int k = col; k < n; ++k)
                A[r * n + k] -= f * A[col * n + k];
            b[r * 2] -= f * b[col * 2];
            b[r * 2 + 1] -= f * b[col * 2 + 1];
        }
    }
    for (int r = n - 1; r >= 0; --r) {
        double s0 = b[r * 2], s1 = b[r * 2 + 1];
        for (int k = r + 1; k < n; ++k)
            s0 -= A[r * n + k] * b[k * 2], s1 -= A[r * n + k] * b[k * 2 + 1];
        const double d = A[r * n + r];
        b[r * 2] = std::abs(d) < 1e-12 ? 0 : s0 / d;
        b[r * 2 + 1] = std::abs(d) < 1e-12 ? 0 : s1 / d;
    }
}

Image warp(const Image &roi, const Points &src, const Points &dst, float faceW)
{
    const int w = roi.w, h = roi.h;
    Points controls = dst;
    std::vector<Pt> moves;
    for (size_t i = 0; i < src.size(); ++i)
        moves.push_back(src[i] - dst[i]); // backward: output point -> where to read
    // Still points around the box keep the background where it is.
    for (int i = 0; i < 6; ++i) {
        const float x = (w - 1) * i / 5.f;
        controls.push_back({x, 0}), controls.push_back({x, float(h - 1)});
        moves.push_back({0, 0}), moves.push_back({0, 0});
    }
    for (int i = 1; i < 5; ++i) {
        const float y = (h - 1) * i / 5.f;
        controls.push_back({0, y}), controls.push_back({float(w - 1), y});
        moves.push_back({0, 0}), moves.push_back({0, 0});
    }
    const int n = int(controls.size());
    const double sigma = faceW * 0.12, k2 = 1.0 / (2 * sigma * sigma);
    std::vector<double> A(size_t(n) * n), weights(size_t(n) * 2);
    for (int i = 0; i < n; ++i) {
        for (int j = 0; j < n; ++j) {
            const double dx = controls[i].x - controls[j].x, dy = controls[i].y - controls[j].y;
            A[size_t(i) * n + j] = std::exp(-(dx * dx + dy * dy) * k2) + (i == j ? 1e-3 : 0);
        }
        weights[i * 2] = moves[i].x, weights[i * 2 + 1] = moves[i].y;
    }
    solve(A, weights, n);

    // The displacement on a coarse grid, then bilinear in between.
    const int step = 10, gw = (w + step - 1) / step + 1, gh = (h + step - 1) / step + 1;
    Mask gx(gw, gh), gy(gw, gh);
    parallelRows(gh, [&](int begin, int end) {
        for (int j = begin; j < end; ++j)
            for (int i = 0; i < gw; ++i) {
                const double x = i * step, y = j * step;
                double fx = 0, fy = 0;
                for (int c = 0; c < n; ++c) {
                    const double dx = x - controls[c].x, dy = y - controls[c].y;
                    const double k = std::exp(-(dx * dx + dy * dy) * k2);
                    fx += k * weights[c * 2], fy += k * weights[c * 2 + 1];
                }
                gx.row(j)[i] = float(fx), gy.row(j)[i] = float(fy);
            }
    });
    Mask fx(w, h), fy(w, h);
    parallelRows(h, [&](int begin, int end) {
        for (int y = begin; y < end; ++y) {
            const float v = float(y) / step;
            const int j = std::min(int(v), gh - 2);
            const float ty = v - j;
            for (int x = 0; x < w; ++x) {
                const float u = float(x) / step;
                const int i = std::min(int(u), gw - 2);
                const float tx = u - i;
                auto at = [&](const Mask &g) {
                    const float top = g.row(j)[i] + (g.row(j)[i + 1] - g.row(j)[i]) * tx;
                    const float bottom = g.row(j + 1)[i] + (g.row(j + 1)[i + 1] - g.row(j + 1)[i]) * tx;
                    return top + (bottom - top) * ty;
                };
                fx.row(y)[x] = at(gx), fy.row(y)[x] = at(gy);
            }
        }
    });
    return remapped(roi, fx, fy);
}

// ---- colour ----
enum class Blend { Soft, Multiply };

void tint(Image &roi, const Mask &mask, const std::array<uint8_t, 3> &colour, float amount, Blend mode)
{
    if (amount <= 0)
        return;
    const Box box = touched(mask);
    if (box.empty())
        return;
    const float c[3] = {colour[0] / 255.f, colour[1] / 255.f, colour[2] / 255.f};
    parallelRows(box.y2 - box.y1, [&](int begin, int end) {
        for (int y = box.y1 + begin; y < box.y1 + end; ++y) {
            uint8_t *row = roi.row(y);
            const float *m = mask.row(y);
            for (int x = box.x1; x < box.x2; ++x) {
                const float a = m[x] * amount;
                if (a <= 0)
                    continue;
                for (int k = 0; k < 3; ++k) {
                    const float b = row[x * 4 + k] / 255.f;
                    float coloured;
                    if (mode == Blend::Multiply)
                        coloured = b * c[k];
                    else // soft light: the skin's texture stays under the colour
                        coloured = c[k] < 0.5f ? 2 * b * c[k] + b * b * (1 - 2 * c[k])
                                               : 2 * b * (1 - c[k]) + std::sqrt(b) * (2 * c[k] - 1);
                    row[x * 4 + k] = uint8_t(std::clamp((b * (1 - a) + coloured * a) * 255.f, 0.f, 255.f));
                }
            }
        }
    });
}

void skin(Image &roi, const Points &p, float amount, float faceW)
{
    const int w = roi.w, h = roi.h;
    // The face up to the forehead: the contour, closed by a curve above the brows.
    float browTop = 1e9f;
    for (const int *brow : {BROW_L, BROW_R})
        for (int k = 0; k < 9; ++k)
            browTop = std::min(browTop, p[brow[k]].y);
    const float up = (p[80].y - browTop) * 0.55f;
    Points face = pick(p, CONTOUR);
    const Points forehead{{p[1].x, browTop - up * 0.4f}, {p[43].x, browTop - up * 0.9f}, {p[72].x, browTop - up},
                          {p[101].x, browTop - up * 0.9f}, {p[17].x, browTop - up * 0.4f}};
    face.insert(face.end(), forehead.rbegin(), forehead.rend());
    const Mask mask = softMask(w, h, {face}, faceW * 0.06f,
                               {convexHull(range(p, 33, 43)), convexHull(range(p, 87, 97)), pick(p, BROW_L),
                                pick(p, BROW_R), pick(p, LIPS_OUT)});

    Image small = halfSize(roi);
    small = smoothSkin(small, 28.f);
    small = smoothSkin(small, 20.f);
    Image soft = small;
    blurImage(soft, faceW * 0.01f);
    const Image smooth = resized(small, w, h), blurred = resized(soft, w, h);

    // Beard shadow: below the nose the skin is evened out towards the cheeks' own tone.
    const Mask cheeks = softMask(w, h, {convexHull(pick(p, {11, 12, 77, 76})), convexHull(pick(p, {27, 28, 83, 82}))}, 3);
    double tone[3] = {0, 0, 0}, count = 0;
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x)
            if (cheeks.row(y)[x] > 0.5f) {
                for (int c = 0; c < 3; ++c)
                    tone[c] += roi.row(y)[x * 4 + c];
                ++count;
            }
    if (count > 0)
        for (double &t : tone)
            t /= count;
    Points jaw = pick(p, {2, 3, 4, 5, 6, 7, 8, 0, 24, 23, 22, 21, 20, 19, 18, 61, 84, 80, 78, 52});
    const Mask jawMask = softMask(w, h, {convexHull(jaw)}, faceW * 0.10f, {pick(p, LIPS_OUT)});

    parallelRows(h, [&](int begin, int end) {
        for (int y = begin; y < end; ++y) {
            uint8_t *o = roi.row(y);
            const uint8_t *s = smooth.row(y), *b = blurred.row(y);
            const float *m = mask.row(y), *j = jawMask.row(y);
            for (int x = 0; x < w; ++x) {
                const float a = m[x] * amount * 0.85f;
                if (a <= 0)
                    continue;
                const float beard = count > 0 ? j[x] * 0.65f : 0.f;
                const float lift[3] = {3, 2, 2};
                for (int c = 0; c < 3; ++c) {
                    const float lifted = b[x * 4 + c] * 0.55f + float(tone[c]) * 0.45f;
                    float v = s[x * 4 + c] * (1 - beard) + lifted * beard;
                    v = v * 1.03f + lift[c];
                    o[x * 4 + c] = uint8_t(std::clamp(o[x * 4 + c] * (1 - a) + v * a, 0.f, 255.f));
                }
            }
        }
    });
}

void lipstick(Image &roi, const Points &p, const Look &look, float amount, float faceW)
{
    const Mask mask = softMask(roi.w, roi.h, {pick(p, LIPS_OUT)}, faceW * 0.012f, {pick(p, LIPS_IN)});
    const Mask shine = softMask(roi.w, roi.h, {convexHull(pick(p, {56, 53, 59, 60}))}, faceW * 0.03f);
    const Box box = touched(mask);
    if (box.empty())
        return;
    // The lipstick's colour with the lips' own light and shade (YCbCr).
    const float tb = look.lipstick[0], tg = look.lipstick[1], tr = look.lipstick[2];
    const float ty = 0.299f * tr + 0.587f * tg + 0.114f * tb;
    const float tcb = tb - ty, tcr = tr - ty;
    for (int y = box.y1; y < box.y2; ++y) {
        uint8_t *row = roi.row(y);
        for (int x = box.x1; x < box.x2; ++x) {
            const float a = mask.row(y)[x] * amount * 0.8f;
            const float gloss = shine.row(y)[x] * amount * 18.f;
            if (a <= 0 && gloss <= 0)
                continue;
            const float b = row[x * 4], g = row[x * 4 + 1], r = row[x * 4 + 2];
            const float lum = (0.299f * r + 0.587f * g + 0.114f * b) * 0.82f + ty * 0.18f;
            const float nb = lum + tcb, nr = lum + tcr;
            const float ng = (lum - 0.299f * nr - 0.114f * nb) / 0.587f;
            const float out[3] = {b * (1 - a) + nb * a + gloss, g * (1 - a) + ng * a + gloss, r * (1 - a) + nr * a + gloss};
            for (int c = 0; c < 3; ++c)
                row[x * 4 + c] = uint8_t(std::clamp(out[c], 0.f, 255.f));
        }
    }
}

// A thick line along `line` drawn into a mask.
void strokeLine(Mask &mask, const Points &line, float thickness)
{
    const float r = thickness / 2;
    for (size_t i = 0; i + 1 < line.size(); ++i) {
        const Pt a = line[i], b = line[i + 1];
        const float len = std::max(distance(a, b), 1e-3f);
        const Pt n{-(b.y - a.y) / len * r, (b.x - a.x) / len * r};
        fillPolygon(mask, {a + n, b + n, b - n, a - n}, 1.f);
        fillPolygon(mask, ellipse(b, r, r, 0, 12), 1.f);
    }
    if (!line.empty())
        fillPolygon(mask, ellipse(line.front(), r, r, 0, 12), 1.f);
}

void eyes(Image &roi, const Points &p, const Look &look, float amount)
{
    for (int side = 0; side < 2; ++side) {
        const int first = side == 0 ? 33 : 87;
        const int *brow = side == 0 ? BROW_L : BROW_R;
        const float outer = side == 0 ? -1.f : 1.f;
        const Points e = range(p, first, first + 10);
        const Points hull = convexHull(e);
        const Pt centre = mean(e);
        Points top;
        for (const Pt &q : hull)
            if (q.y <= centre.y + 1)
                top.push_back(q);
        std::sort(top.begin(), top.end(), [](Pt a, Pt b) { return a.x < b.x; });
        if (top.size() < 3)
            continue;
        const float eyeW = top.back().x - top.front().x;
        Points browPoints;
        for (int k = 0; k < 9; ++k)
            browPoints.push_back(p[brow[k]]);
        const float rise = (mean(browPoints).y - centre.y) * 0.55f;
        // Eyeshadow: between the upper lid and the brow.
        Points lid = top;
        for (auto it = top.rbegin(); it != top.rend(); ++it)
            lid.push_back({it->x, it->y + rise});
        const Mask shadow = softMask(roi.w, roi.h, {lid}, eyeW * 0.35f, {hull});
        tint(roi, shadow, look.shadow, amount * 0.55f, Blend::Multiply);
        // Eyeliner along the upper lid, with a small wing at the outer corner.
        const Pt corner = outer > 0 ? top.back() : top.front();
        const Pt wing = corner + Pt{outer * eyeW * 0.22f, -eyeW * 0.10f};
        Points line = top;
        if (outer > 0)
            line.push_back(wing);
        else
            line.insert(line.begin(), wing);
        Mask liner(roi.w, roi.h);
        strokeLine(liner, line, std::max(2.f, eyeW * 0.08f));
        Box area = touched(liner, 0.f);
        area = {std::max(0, area.x1 - 3), std::max(0, area.y1 - 3), std::min(roi.w, area.x2 + 3), std::min(roi.h, area.y2 + 3)};
        blurMask(liner, 0.8f, area);
        tint(roi, liner, {15, 10, 15}, std::min(1.f, amount * 1.2f), Blend::Multiply);
    }
}

void blush(Image &roi, const Points &p, const Look &look, float amount, float faceW)
{
    std::vector<Points> cheeks;
    for (auto [side, wing] : {std::pair{p[12], p[77]}, std::pair{p[28], p[83]}}) {
        Pt centre = side * 0.55f + wing * 0.45f;
        centre.y -= faceW * 0.03f;
        cheeks.push_back(ellipse(centre, faceW * 0.11f, faceW * 0.07f, side.x < wing.x ? -15.f : 15.f));
    }
    const Mask mask = softMask(roi.w, roi.h, cheeks, faceW * 0.25f);
    tint(roi, mask, look.blush, amount * 0.45f, Blend::Soft);
}
} // namespace

void applyGirl(const View &frame, const FacePoints &points, const Look &look)
{
    Points p(points.begin(), points.end());
    const float faceW = distance(p[1], p[17]);
    if (faceW < 40)
        return;
    float x1 = 1e9f, y1 = 1e9f, x2 = -1e9f, y2 = -1e9f;
    for (const Pt &q : p) {
        x1 = std::min(x1, q.x), y1 = std::min(y1, q.y);
        x2 = std::max(x2, q.x), y2 = std::max(y2, q.y);
    }
    // The box around the face, with room for the warp.
    const int bx1 = std::max(0, int(x1 - faceW * 0.45f)), by1 = std::max(0, int(y1 - faceW * 0.80f));
    const int bx2 = std::min(frame.w, int(x2 + faceW * 0.45f)), by2 = std::min(frame.h, int(y2 + faceW * 0.45f));
    if (bx2 - bx1 < 40 || by2 - by1 < 40)
        return;
    Image roi = copyRegion(frame, bx1, by1, bx2 - bx1, by2 - by1);
    for (Pt &q : p)
        q = q - Pt{float(bx1), float(by1)};

    if (look.shape > 0) {
        const Points moved = targets(p, look.shape);
        roi = warp(roi, p, moved, faceW);
        p = moved;
    }
    if (look.skin > 0)
        skin(roi, p, look.skin, faceW);
    if (look.makeup > 0) {
        blush(roi, p, look, look.makeup, faceW);
        eyes(roi, p, look, look.makeup);
        lipstick(roi, p, look, look.makeup, faceW);
    }
    pasteRegion(roi, frame, bx1, by1);
}
