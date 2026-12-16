# ANDY Cam. Built by build.bat (Windows, MSYS2) or build.sh (Linux, for testing).
# ONNX Runtime comes from ORT_DIR (include/ and lib/, as build.bat lays it out).
TEMPLATE = app
TARGET = andycam
QT += core gui widgets qml quick quickcontrols2 multimedia network
CONFIG += c++17 release
CONFIG -= debug_and_release

SOURCES += src/main.cpp src/controller.cpp src/pipeline.cpp src/virtualcamera.cpp \
           src/cameraframe.cpp src/oscserver.cpp src/image.cpp src/facetracker.cpp src/girlfilter.cpp
HEADERS += src/controller.h src/pipeline.h src/virtualcamera.h src/cameraframe.h src/oscserver.h \
           src/image.h src/facetracker.h src/girlfilter.h
RESOURCES += resources.qrc

ORT_DIR = $$(ORT_DIR)
isEmpty(ORT_DIR): ORT_DIR = $$PWD/deps/onnxruntime
INCLUDEPATH += $$ORT_DIR/include
LIBS += -L$$ORT_DIR/lib -lonnxruntime
QMAKE_CXXFLAGS_RELEASE -= -O2
QMAKE_CXXFLAGS_RELEASE += -O3

win32 {
    LIBS += -ladvapi32 -ldxgi
    CONFIG += windows
    QMAKE_TARGET_DESCRIPTION = "ANDY Cam"
    QMAKE_TARGET_PRODUCT = "ANDY Cam"
    RC_ICONS = andycam.ico
}
unix: QMAKE_LFLAGS += -Wl,-rpath,$$ORT_DIR/lib
