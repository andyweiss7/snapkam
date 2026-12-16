"""Face tracking on the graphics card.

Two small ONNX models from InsightFace's buffalo_s pack (non-commercial use):
  det_500m.onnx  - SCRFD face detector (finds the face box)
  2d106det.onnx  - 106 face points (contour, brows, eyes, nose, lips)

They run with ONNX Runtime on the RTX card (DirectML, or CUDA when installed);
the processor is only used if no graphics card answers.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import cv2
import numpy as np
import onnxruntime as ort

MODELS = Path(__file__).resolve().parent / "models"


def gpu_session(path: Path) -> ort.InferenceSession:
    wanted = ["CUDAExecutionProvider", "DmlExecutionProvider", "CPUExecutionProvider"]
    available = ort.get_available_providers()
    providers = [p for p in wanted if p in available]
    options = ort.SessionOptions()
    options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    return ort.InferenceSession(str(path), options, providers=providers)


@dataclass
class Face:
    box: np.ndarray      # x1, y1, x2, y2
    points: np.ndarray   # 106 x 2, in frame pixels


class FaceTracker:
    """Finds the biggest face, then follows it with its 106 points.

    The detector only runs when the face is lost or every `redetect` frames:
    in between, the box comes from the last points, which is faster and steadier.
    """

    def __init__(self, redetect: int = 15, smoothing: float = 0.55):
        self.detector = gpu_session(MODELS / "det_500m.onnx")
        self.landmarks = gpu_session(MODELS / "2d106det.onnx")
        names = {"CUDAExecutionProvider": "GPU (CUDA)", "DmlExecutionProvider": "GPU (DirectML)",
                 "CPUExecutionProvider": "CPU"}
        self.device = names.get(self.landmarks.get_providers()[0], self.landmarks.get_providers()[0])
        self.redetect = redetect
        self.smoothing = smoothing  # 0 = raw points, closer to 1 = steadier but slower
        self.frames = 0
        self.last: Face | None = None
        # Where the detector's box sits around the points (in parts of their width and height):
        # the points reach from brows to chin, the box takes in the forehead.
        self.margins = np.array([-0.05, -0.35, 0.05, 0.05], np.float32)

    # ---- detection (SCRFD) -------------------------------------------------
    def detect(self, frame: np.ndarray, size: int = 640, threshold: float = 0.5) -> np.ndarray | None:
        h, w = frame.shape[:2]
        scale = size / max(h, w)
        resized = cv2.resize(frame, (int(w * scale), int(h * scale)))
        canvas = np.zeros((size, size, 3), np.uint8)
        canvas[: resized.shape[0], : resized.shape[1]] = resized
        blob = cv2.dnn.blobFromImage(canvas, 1 / 128, (size, size), (127.5, 127.5, 127.5), swapRB=True)
        outputs = self.detector.run(None, {self.detector.get_inputs()[0].name: blob})
        best, best_area = None, 0.0
        for index, stride in enumerate((8, 16, 32)):
            scores = outputs[index][:, 0]
            distances = outputs[index + 3] * stride
            cells = size // stride
            ys, xs = np.mgrid[:cells, :cells]
            centers = np.stack([xs, ys], -1).reshape(-1, 2).astype(np.float32) * stride
            centers = np.repeat(centers, 2, axis=0)  # two anchors per cell
            for i in np.where(scores >= threshold)[0]:
                x1, y1 = centers[i] - distances[i, :2]
                x2, y2 = centers[i] + distances[i, 2:]
                area = (x2 - x1) * (y2 - y1)
                if area > best_area:
                    best, best_area = np.array([x1, y1, x2, y2]) / scale, area
        return best

    # ---- 106 points ----------------------------------------------------------
    def points(self, frame: np.ndarray, box: np.ndarray) -> np.ndarray:
        size = 192
        cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
        scale = size / (max(box[2] - box[0], box[3] - box[1]) * 1.5)
        matrix = np.array([[scale, 0, size / 2 - cx * scale], [0, scale, size / 2 - cy * scale]], np.float32)
        crop = cv2.warpAffine(frame, matrix, (size, size), borderValue=0)
        blob = cv2.dnn.blobFromImage(crop, 1.0, (size, size), (0, 0, 0), swapRB=True)
        out = self.landmarks.run(None, {self.landmarks.get_inputs()[0].name: blob})[0].reshape(-1, 2)
        out = (out + 1) * (size / 2)
        inverse = cv2.invertAffineTransform(matrix)
        return out @ inverse[:, :2].T + inverse[:, 2]

    def track(self, frame: np.ndarray) -> Face | None:
        self.frames += 1
        box = None
        detected = False
        if self.last is not None and self.frames % self.redetect:
            p = self.last.points
            b = np.array([p[:, 0].min(), p[:, 1].min(), p[:, 0].max(), p[:, 1].max()])
            wh = np.array([b[2] - b[0], b[3] - b[1]] * 2)
            box = b + self.margins * wh
        if box is None:
            box = self.detect(frame)
            detected = True
            if box is None:
                self.last = None
                return None
        points = self.points(frame, box)
        if detected:
            b = np.array([points[:, 0].min(), points[:, 1].min(), points[:, 0].max(), points[:, 1].max()])
            wh = np.maximum(np.array([b[2] - b[0], b[3] - b[1]] * 2), 1)
            self.margins = ((np.asarray(box) - b) / wh).astype(np.float32)
        if self.last is not None:
            # Steadier points: a still face does not shimmer, a moving one follows at once.
            moved = np.linalg.norm(points - self.last.points, axis=1).mean()
            keep = self.smoothing * float(np.exp(-moved / 3.0))
            points = self.last.points * keep + points * (1 - keep)
        width = points[:, 0].max() - points[:, 0].min()
        if width < 20:  # lost it
            self.last = None
            return None
        self.last = Face(box, points)
        return self.last
