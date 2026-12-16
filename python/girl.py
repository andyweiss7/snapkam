"""The "girl" filter: a softer, more feminine face, drawn from the 106 face points.

Three layers, each with its own strength (0..1):
  shape   - slimmer jaw and chin, bigger eyes, narrower nose, fuller lips, higher brows
  skin    - smoother skin, less beard shadow, a light glow
  makeup  - eyeliner, eyeshadow, blush, lipstick

Everything is done on a box around the face only, so the cost does not grow with 1080p.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import cv2
import numpy as np

# The 106 points (InsightFace 2d106det), in drawing order.
CONTOUR = [1, 9, 10, 11, 12, 13, 14, 15, 16, 2, 3, 4, 5, 6, 7, 8, 0,
           24, 23, 22, 21, 20, 19, 18, 32, 31, 30, 29, 28, 27, 26, 25, 17]
BROW_L = [43, 48, 49, 51, 50, 46, 47, 45, 44]
BROW_R = [102, 103, 104, 105, 101, 100, 99, 98, 97]
EYE_L = list(range(33, 43))
EYE_R = list(range(87, 97))
NOSE = list(range(72, 87))
NOSE_WINGS = [76, 77, 78, 79, 82, 83, 84, 85]
LIPS_OUT = [52, 64, 63, 71, 67, 68, 61, 58, 59, 53, 56, 55]
LIPS_IN = [65, 66, 62, 70, 69, 57, 60, 54]
MOUTH = LIPS_OUT + LIPS_IN
CHIN = 0


@dataclass
class Look:
    shape: float = 0.7
    skin: float = 0.7
    makeup: float = 0.7
    lipstick: tuple = (60, 40, 190)   # BGR
    blush: tuple = (150, 120, 235)    # BGR
    shadow: tuple = (110, 80, 120)    # BGR, eyeshadow
    extra: dict = field(default_factory=dict)


def _soft_mask(shape, polygons, blur, holes=()):
    """A feathered mask; only the box around the polygons is worked on."""
    mask = np.zeros(shape, np.float32)
    every = np.vstack([np.asarray(poly, np.float32).reshape(-1, 2) for poly in polygons])
    blur = max(1, int(blur)) | 1
    margin = blur * 2
    x1, y1 = np.maximum(0, np.floor(every.min(0)).astype(int) - margin)
    x2, y2 = np.minimum([shape[1], shape[0]], np.ceil(every.max(0)).astype(int) + margin + 1)
    if x2 <= x1 or y2 <= y1:
        return mask
    part = np.zeros((y2 - y1, x2 - x1), np.uint8)
    offset = np.array([x1, y1], np.float32)
    for poly in polygons:
        cv2.fillPoly(part, [np.round(np.asarray(poly) - offset).astype(np.int32)], 255)
    for poly in holes:
        cv2.fillPoly(part, [np.round(np.asarray(poly) - offset).astype(np.int32)], 0)
    mask[y1:y2, x1:x2] = cv2.GaussianBlur(part, (blur, blur), 0).astype(np.float32) / 255.0
    return mask


def _box(mask):
    """The part of the picture a mask touches: (slice, slice), or None."""
    ys, xs = np.nonzero(mask > 0.004)
    if len(xs) == 0:
        return None
    return slice(ys.min(), ys.max() + 1), slice(xs.min(), xs.max() + 1)


def _hull(points):
    return cv2.convexHull(np.round(points).astype(np.int32)).reshape(-1, 2).astype(np.float32)


# ---------------------------------------------------------------------------
# Shape: moved control points, a smooth displacement in between (Gaussian RBF).
# ---------------------------------------------------------------------------
def _targets(p: np.ndarray, amount: float) -> np.ndarray:
    q = p.copy()
    face_w = np.linalg.norm(p[1] - p[17])
    mid_x = (p[72, 0] + p[80, 0] + p[CHIN, 0]) / 3

    # Jaw and chin: the lower contour comes in towards the middle; the chin comes up a little.
    for rank, i in enumerate(CONTOUR):
        t = abs(rank - 16) / 16.0               # 0 at the chin, 1 at the temples
        pull = 0.10 * amount * np.sin(np.pi * min(1.0, (1 - t) * 1.3)) if t < 0.95 else 0.0
        q[i, 0] += (mid_x - p[i, 0]) * pull
    q[CHIN, 1] -= 0.025 * face_w * amount

    # Eyes: bigger, about their centres.
    for eye in (EYE_L, EYE_R):
        centre = p[eye].mean(0)
        q[eye] = centre + (p[eye] - centre) * (1 + 0.16 * amount)

    # Nose: narrower wings.
    nose_x = p[[72, 73, 74, 80]].mean(0)[0]
    for i in NOSE_WINGS:
        q[i, 0] += (nose_x - p[i, 0]) * 0.18 * amount

    # Lips: fuller, mostly up and down.
    centre = p[MOUTH].mean(0)
    q[MOUTH, 1] = centre[1] + (p[MOUTH, 1] - centre[1]) * (1 + 0.14 * amount)
    q[MOUTH, 0] = centre[0] + (p[MOUTH, 0] - centre[0]) * (1 - 0.03 * amount)

    # Brows: a little higher, the outer ends most (a gentle arch).
    for brow, outer in ((BROW_L, 43), (BROW_R, 101)):
        inner = p[brow].mean(0)
        for i in brow:
            lift = 0.025 + 0.02 * (np.linalg.norm(p[i] - p[72]) / face_w)
            q[i, 1] -= lift * face_w * amount
    return q


def _warp(roi: np.ndarray, src: np.ndarray, dst: np.ndarray, face_w: float) -> np.ndarray:
    h, w = roi.shape[:2]
    # Still points around the face keep the background where it is.
    ring = []
    for x in np.linspace(0, w - 1, 6):
        ring += [(x, 0), (x, h - 1)]
    for y in np.linspace(0, h - 1, 6)[1:-1]:
        ring += [(0, y), (w - 1, y)]
    ring = np.array(ring, np.float32)
    controls = np.vstack([dst, ring])
    moves = np.vstack([src - dst, np.zeros_like(ring)])  # backward: output point -> where to read

    sigma = face_w * 0.12
    def kernel(a, b):
        d2 = ((a[:, None, :] - b[None, :, :]) ** 2).sum(-1)
        return np.exp(-d2 / (2 * sigma * sigma))
    K = kernel(controls, controls) + np.eye(len(controls)) * 1e-3
    weights = np.linalg.solve(K, moves)

    step = 10
    gy, gx = np.mgrid[0:h:step, 0:w:step]
    grid = np.stack([gx.ravel(), gy.ravel()], -1).astype(np.float32)
    field_ = kernel(grid, controls) @ weights
    fx = cv2.resize(field_[:, 0].reshape(gx.shape).astype(np.float32), (w, h), interpolation=cv2.INTER_LINEAR)
    fy = cv2.resize(field_[:, 1].reshape(gx.shape).astype(np.float32), (w, h), interpolation=cv2.INTER_LINEAR)
    xs, ys = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
    return cv2.remap(roi, xs + fx, ys + fy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)


# ---------------------------------------------------------------------------
# Skin and makeup
# ---------------------------------------------------------------------------
def _skin(roi, p, amount, face_w):
    h, w = roi.shape[:2]
    # The face up to the forehead: the contour, closed by a curve above the brows.
    brow_top = np.vstack([p[BROW_L], p[BROW_R]])[:, 1].min()
    up = (p[80, 1] - brow_top) * 0.55
    forehead = np.array([[p[1, 0], brow_top - up * 0.4], [p[43, 0], brow_top - up * 0.9],
                         [p[72, 0], brow_top - up], [p[101, 0], brow_top - up * 0.9],
                         [p[17, 0], brow_top - up * 0.4]], np.float32)
    face = np.vstack([p[CONTOUR], forehead[::-1]])
    holes = [_hull(p[EYE_L]) , _hull(p[EYE_R]), p[BROW_L], p[BROW_R], p[LIPS_OUT]]
    mask = _soft_mask((h, w), [face], face_w * 0.06, holes)

    small = cv2.resize(roi, None, fx=0.5, fy=0.5, interpolation=cv2.INTER_AREA)
    smooth = cv2.bilateralFilter(small, 9, 28, 7)
    smooth = cv2.bilateralFilter(smooth, 9, 20, 5)
    smooth = cv2.resize(smooth, (w, h), interpolation=cv2.INTER_LINEAR)

    # Beard shadow: below the nose the skin is evened out towards the cheeks' own tone.
    cheeks = np.vstack([p[[11, 12, 76, 77]], p[[27, 28, 82, 83]]])
    tone_mask = _soft_mask((h, w), [_hull(p[[11, 12, 77, 76]]), _hull(p[[27, 28, 83, 82]])], 3)
    tone = (roi.reshape(-1, 3)[tone_mask.ravel() > 0.5].mean(0) if (tone_mask > 0.5).any()
            else roi.reshape(-1, 3).mean(0))
    jaw = np.vstack([p[[2, 3, 4, 5, 6, 7, 8, 0, 24, 23, 22, 21, 20, 19, 18]], p[[61, 84, 80, 78, 52]]])
    jaw_mask = _soft_mask((h, w), [_hull(jaw)], face_w * 0.10, [p[LIPS_OUT]])
    blur = cv2.GaussianBlur(smooth, (0, 0), face_w * 0.02)
    lifted = blur.astype(np.float32) * 0.55 + tone.astype(np.float32) * 0.45
    smooth = smooth.astype(np.float32)
    smooth = smooth * (1 - jaw_mask[..., None] * 0.65) + lifted * (jaw_mask[..., None] * 0.65)

    # A little glow: lighter, warmer skin.
    smooth = smooth * 1.03 + np.array([3, 2, 2], np.float32)
    a = (mask * amount * 0.85)[..., None]
    return np.clip(roi.astype(np.float32) * (1 - a) + smooth * a, 0, 255).astype(np.uint8)


def _tint(roi, mask, colour, amount, mode="soft"):
    if amount <= 0:
        return roi
    box = _box(mask)
    if box is None:
        return roi
    base = roi[box].astype(np.float32) / 255.0
    m = mask[box]
    c = np.array(colour, np.float32) / 255.0
    if mode == "multiply":
        coloured = base * c
    else:  # soft light keeps the skin's texture under the colour
        coloured = np.where(c < 0.5, 2 * base * c + base * base * (1 - 2 * c),
                            2 * base * (1 - c) + np.sqrt(base) * (2 * c - 1))
    a = (m * amount)[..., None]
    out = roi.copy()
    out[box] = np.clip((base * (1 - a) + coloured * a) * 255, 0, 255).astype(np.uint8)
    return out


def _lipstick(roi, p, look, amount, face_w):
    h, w = roi.shape[:2]
    mask = _soft_mask((h, w), [p[LIPS_OUT]], face_w * 0.012, [p[LIPS_IN]])
    box = _box(mask)
    if box is None:
        return roi
    part = roi[box]
    lab = cv2.cvtColor(part, cv2.COLOR_BGR2LAB).astype(np.float32)
    target = cv2.cvtColor(np.uint8([[look.lipstick]]), cv2.COLOR_BGR2LAB)[0, 0].astype(np.float32)
    coloured = lab.copy()
    coloured[..., 0] = lab[..., 0] * 0.82 + target[0] * 0.18
    coloured[..., 1:] = target[1:]
    a = (mask[box] * amount * 0.8)[..., None]
    lab = lab * (1 - a) + coloured * a
    part = cv2.cvtColor(np.clip(lab, 0, 255).astype(np.uint8), cv2.COLOR_LAB2BGR)
    # A soft shine on the lower lip.
    shine = _soft_mask((h, w), [_hull(p[[56, 53, 59, 60]])], face_w * 0.03)[box]
    out = roi.copy()
    out[box] = np.clip(part.astype(np.float32) + (shine * amount * 18)[..., None], 0, 255).astype(np.uint8)
    return out


def _eyes(roi, p, look, amount, face_w):
    h, w = roi.shape[:2]
    out = roi
    for eye, brow, outer_sign in ((EYE_L, BROW_L, -1), (EYE_R, BROW_R, 1)):
        e = p[eye]
        hull = _hull(e)
        centre = e.mean(0)
        top = hull[hull[:, 1] <= centre[1] + 1]
        top = top[np.argsort(top[:, 0])]
        if len(top) < 3:
            continue
        eye_w = top[:, 0].max() - top[:, 0].min()
        # Eyeshadow: between the upper lid and the brow.
        brow_low = p[brow][np.argsort(p[brow][:, 0])]
        lid = np.vstack([top, (top[::-1] + (brow_low.mean(0) - centre) * np.array([0.0, 0.55]))])
        shadow = _soft_mask((h, w), [lid], eye_w * 0.35, [hull])
        out = _tint(out, shadow, look.shadow, amount * 0.55, "multiply")
        # Eyeliner along the upper lid, with a small wing at the outer corner.
        corner = top[-1] if outer_sign > 0 else top[0]
        wing = corner + np.array([outer_sign * eye_w * 0.22, -eye_w * 0.10])
        line = np.vstack([top, wing]) if outer_sign > 0 else np.vstack([wing, top])
        liner = np.zeros((h, w), np.uint8)
        thick = max(2, int(eye_w * 0.08))
        cv2.polylines(liner, [np.round(line).astype(np.int32)], False, 255, thick, cv2.LINE_AA)
        liner = cv2.GaussianBlur(liner, (3, 3), 0).astype(np.float32) / 255.0
        out = _tint(out, liner, (15, 10, 15), min(1.0, amount * 1.2), "multiply")
    return out


def _blush(roi, p, look, amount, face_w):
    h, w = roi.shape[:2]
    cheeks = []
    for side, nose_wing in ((p[12], p[77]), (p[28], p[83])):
        centre = side * 0.55 + nose_wing * 0.45
        centre[1] -= face_w * 0.03
        cheeks.append(cv2.ellipse2Poly(tuple(np.round(centre).astype(int)), (int(face_w * 0.11), int(face_w * 0.07)),
                                       -15 if side[0] < nose_wing[0] else 15, 0, 360, 10))
    mask = _soft_mask((h, w), cheeks, face_w * 0.25)
    return _tint(roi, mask, look.blush, amount * 0.45, "soft")


class GirlFilter:
    def __init__(self, look: Look | None = None):
        self.look = look or Look()

    def apply(self, frame: np.ndarray, points: np.ndarray) -> np.ndarray:
        look = self.look
        p = points.astype(np.float32)
        face_w = float(np.linalg.norm(p[1] - p[17]))
        if face_w < 40:
            return frame
        # The box around the face, with room for the warp.
        h, w = frame.shape[:2]
        x1, y1 = p.min(0) - face_w * 0.45
        x2, y2 = p.max(0) + face_w * 0.45
        y1 -= face_w * 0.35
        x1, y1 = int(max(0, x1)), int(max(0, y1))
        x2, y2 = int(min(w, x2)), int(min(h, y2))
        if x2 - x1 < 40 or y2 - y1 < 40:
            return frame
        roi = frame[y1:y2, x1:x2].copy()
        q = p - np.array([x1, y1], np.float32)

        if look.shape > 0:
            moved = _targets(q, look.shape)
            roi = _warp(roi, q, moved, face_w)
            q = moved
        if look.skin > 0:
            roi = _skin(roi, q, look.skin, face_w)
        if look.makeup > 0:
            roi = _blush(roi, q, look, look.makeup, face_w)
            roi = _eyes(roi, q, look, look.makeup, face_w)
            roi = _lipstick(roi, q, look, look.makeup, face_w)

        out = frame.copy()
        out[y1:y2, x1:x2] = roi
        return out
