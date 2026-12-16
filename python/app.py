"""ANDY Cam (Python): the camera, one filter, and a virtual camera for OBS.

    python app.py              start with the saved settings
    python app.py --camera 1   use the second camera
    python app.py --list       list the cameras and quit
    python app.py --video x.mp4  try the filter on a video

Keys in the window:
    F  filter on / off          V  virtual camera on / off
    C  next camera              M  mirror
    P  show the face points     Q or Esc  quit

OSC (optional, port 9010 by default):
    /andycam/filter 0|1         /andycam/shape 0..1
    /andycam/skin 0..1          /andycam/makeup 0..1
"""
from __future__ import annotations

import argparse
import json
import os
import threading
import time
from pathlib import Path

import cv2
import numpy as np

from face import FaceTracker
from girl import GirlFilter, Look

HERE = Path(__file__).resolve().parent
SETTINGS = HERE / "settings.json"
WINDOW = "ANDY Cam"
DEFAULTS = {"camera": 0, "width": 1920, "height": 1080, "fps": 30, "filter": True, "virtual": True,
            "mirror": False, "shape": 70, "skin": 70, "makeup": 70, "osc_port": 9010}


def load_settings() -> dict:
    settings = dict(DEFAULTS)
    try:
        settings.update(json.loads(SETTINGS.read_text()))
    except (OSError, ValueError):
        pass
    return settings


def save_settings(settings: dict) -> None:
    try:
        SETTINGS.write_text(json.dumps(settings, indent=2))
    except OSError:
        pass


class Camera:
    """Reads the camera on its own thread; `latest()` always gives the newest frame."""

    def __init__(self, index, width: int, height: int, fps: int):
        self.file = isinstance(index, str)  # a video file, for trying the filter without a camera
        backend = cv2.CAP_DSHOW if os.name == "nt" and not self.file else cv2.CAP_ANY
        self.capture = cv2.VideoCapture(index, backend)
        self.capture.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
        self.capture.set(cv2.CAP_PROP_FRAME_WIDTH, width)
        self.capture.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
        self.capture.set(cv2.CAP_PROP_FPS, fps)
        self.capture.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        self.frame = None
        self.count = 0
        self.lock = threading.Lock()
        self.running = self.capture.isOpened()
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _run(self):
        while self.running:
            ok, frame = self.capture.read()
            if not ok:
                if self.file:  # start the video again
                    self.capture.set(cv2.CAP_PROP_POS_FRAMES, 0)
                time.sleep(0.01)
                continue
            if self.file:
                time.sleep(1 / 30)
            with self.lock:
                self.frame, self.count = frame, self.count + 1

    def latest(self):
        with self.lock:
            return self.frame, self.count

    @property
    def size(self):
        return int(self.capture.get(cv2.CAP_PROP_FRAME_WIDTH)), int(self.capture.get(cv2.CAP_PROP_FRAME_HEIGHT))

    def close(self):
        self.running = False
        self.thread.join(timeout=1)
        self.capture.release()


class VirtualCamera:
    """Sends the picture to a virtual camera OBS can add (OBS Virtual Camera or Unity Capture)."""

    def __init__(self):
        self.camera = None
        self.problem = ""

    def start(self, width: int, height: int, fps: int) -> bool:
        try:
            import pyvirtualcam
        except ImportError:
            self.problem = "pyvirtualcam is not installed (run setup.bat)."
            return False
        for backend in ("obs", "unitycapture", None):
            try:
                self.camera = pyvirtualcam.Camera(width, height, fps, backend=backend,
                                                  fmt=pyvirtualcam.PixelFormat.BGR)
                self.problem = ""
                return True
            except Exception as error:  # noqa: BLE001 - every backend may fail in its own way
                self.problem = str(error)
        self.camera = None
        return False

    def send(self, frame: np.ndarray) -> None:
        if self.camera is not None:
            self.camera.send(frame)

    @property
    def device(self) -> str:
        return self.camera.device if self.camera is not None else ""

    def stop(self) -> None:
        if self.camera is not None:
            self.camera.close()
            self.camera = None


def start_osc(port: int, settings: dict):
    try:
        from pythonosc import dispatcher, osc_server
    except ImportError:
        return None
    routes = dispatcher.Dispatcher()

    def setter(key, scale):
        def handle(_address, *values):
            if values:
                settings[key] = bool(values[0]) if scale is None else int(float(values[0]) * scale)
        return handle

    routes.map("/andycam/filter", setter("filter", None))
    for key in ("shape", "skin", "makeup"):
        routes.map(f"/andycam/{key}", setter(key, 100))
    try:
        server = osc_server.ThreadingOSCUDPServer(("0.0.0.0", port), routes)
    except OSError:
        return None
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def list_cameras(limit: int = 6) -> list[int]:
    found = []
    for index in range(limit):
        capture = cv2.VideoCapture(index, cv2.CAP_DSHOW if os.name == "nt" else cv2.CAP_ANY)
        if capture.isOpened():
            found.append(index)
        capture.release()
    return found


def draw_bar(view: np.ndarray, lines: list[str]) -> None:
    cv2.rectangle(view, (0, 0), (view.shape[1], 30), (16, 12, 10), -1)
    cv2.putText(view, "   |   ".join(lines), (10, 21), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (235, 235, 235), 1, cv2.LINE_AA)


def main() -> int:
    parser = argparse.ArgumentParser(description="ANDY Cam: one filter, live.")
    parser.add_argument("--camera", type=int)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--video", help="a video file instead of the camera, for trying the filter")
    args = parser.parse_args()
    if args.list:
        print("Cameras:", list_cameras() or "none")
        return 0

    settings = load_settings()
    if args.camera is not None:
        settings["camera"] = args.camera
    source = args.video if args.video else settings["camera"]

    tracker = FaceTracker()
    girl = GirlFilter(Look())
    camera = Camera(source, settings["width"], settings["height"], settings["fps"])
    if not camera.running:
        print(f"Camera {settings['camera']} does not open. Try: python app.py --list")
        return 1
    virtual = VirtualCamera()
    osc = start_osc(settings["osc_port"], settings)

    cv2.namedWindow(WINDOW, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(WINDOW, 1280, 760)
    for key in ("shape", "skin", "makeup"):
        cv2.createTrackbar(key.capitalize(), WINDOW, int(settings[key]), 100, lambda v, k=key: settings.__setitem__(k, v))

    show_points = False
    last_count, fps, clock = -1, 0.0, time.perf_counter()
    print(f"Face tracking on: {tracker.device}. Keys: F filter, V virtual camera, C camera, M mirror, P points, Q quit.")
    try:
        while True:
            frame, count = camera.latest()
            if frame is None or count == last_count:
                key = cv2.waitKey(2) & 0xFF
                if key in (ord("q"), 27):
                    break
                continue
            last_count = count
            if settings["mirror"]:
                frame = cv2.flip(frame, 1)

            girl.look.shape = settings["shape"] / 100
            girl.look.skin = settings["skin"] / 100
            girl.look.makeup = settings["makeup"] / 100
            face = tracker.track(frame)
            out = girl.apply(frame, face.points) if (face is not None and settings["filter"]) else frame

            if settings["virtual"] and virtual.camera is None and not virtual.problem:
                h, w = out.shape[:2]
                if virtual.start(w, h, settings["fps"]):
                    print("Virtual camera:", virtual.device)
                else:
                    print("Virtual camera not available:", virtual.problem)
            if not settings["virtual"] and virtual.camera is not None:
                virtual.stop()
            virtual.send(out)

            now = time.perf_counter()
            fps = fps * 0.9 + (1.0 / max(now - clock, 1e-3)) * 0.1
            clock = now
            view = cv2.resize(out, (1280, int(1280 * out.shape[0] / out.shape[1])), interpolation=cv2.INTER_AREA)
            if show_points and face is not None:
                k = view.shape[1] / out.shape[1]
                for x, y in face.points:
                    cv2.circle(view, (int(x * k), int(y * k)), 2, (80, 255, 120), -1)
            draw_bar(view, [f"{fps:4.1f} fps", f"face: {tracker.device}" if face is not None else "no face",
                            "filter ON" if settings["filter"] else "filter off",
                            f"virtual cam: {virtual.device}" if virtual.camera else "virtual cam off",
                            "F V C M P Q"])
            cv2.imshow(WINDOW, view)

            key = cv2.waitKey(1) & 0xFF
            if key in (ord("q"), 27) or cv2.getWindowProperty(WINDOW, cv2.WND_PROP_VISIBLE) < 1:
                break
            if key == ord("f"):
                settings["filter"] = not settings["filter"]
            elif key == ord("v"):
                settings["virtual"] = not settings["virtual"]
                virtual.problem = ""
            elif key == ord("m"):
                settings["mirror"] = not settings["mirror"]
            elif key == ord("p"):
                show_points = not show_points
            elif key == ord("c"):
                cameras = list_cameras()
                if cameras:
                    camera.close()
                    following = [c for c in cameras if c > settings["camera"]]
                    settings["camera"] = following[0] if following else cameras[0]
                    camera = Camera(settings["camera"], settings["width"], settings["height"], settings["fps"])
                    virtual.stop()
                    virtual.problem = ""
    finally:
        save_settings(settings)
        camera.close()
        virtual.stop()
        if osc is not None:
            osc.shutdown()
        cv2.destroyAllWindows()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
