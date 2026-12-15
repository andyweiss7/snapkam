#pragma once

#include "facetrack.h"
#include <QImage>
#include <QList>
#include <QString>

// Face tracking on an NVIDIA RTX card with the NVIDIA Maxine AR SDK, when it is installed
// (Windows; "NVIDIA AR SDK" in the installed programs). The SDK is loaded at run time
// (nvARPose.dll, NVCVImage.dll), so SnapKam needs neither it nor CUDA to build or to start.
// It finds the face and its 68 landmarks on the graphics card, in the same order as dlib's,
// in place of the dlib predictor and the Python face helpers.
namespace MaxineFace {

// Whether the user wants it (Réglages). Read wherever faces are tracked.
void setWanted(bool wanted);
bool wanted();

// Loads the SDK and its landmark model once for the whole program. Safe from any thread.
// True when it can be used. Later calls return at once.
bool start();
bool ready();
// One line for Réglages: what was loaded, or why not.
QString status();

// The faces in `frame` (at most one), in its pixels. False when the SDK failed on this
// frame: the caller then tracks faces its own way.
bool locate(const QImage &frame, QList<Landmarks> &faces);

// Forgets the face followed so far (a new camera or Lens).
void reset();

} // namespace MaxineFace
