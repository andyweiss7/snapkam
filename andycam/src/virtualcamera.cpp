#include "virtualcamera.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QObject>

#ifdef Q_OS_WIN
#include <windows.h>

namespace {
QString dllPath()
{
    return QDir(QCoreApplication::applicationDirPath()).filePath("andycam-camera64.dll");
}

// The class ID in camera/andycam_camera.cpp, which build.bat registers.
const wchar_t registration[] = L"CLSID\\{6B2A47B0-5C1E-4F43-9C38-2D7E1A9B5E10}\\InprocServer32";

void *symbol(void *library, const char *name)
{
    return reinterpret_cast<void *>(GetProcAddress(static_cast<HMODULE>(library), name));
}
} // namespace

VirtualCamera::~VirtualCamera()
{
    stop();
    if (library)
        FreeLibrary(static_cast<HMODULE>(library));
}

bool VirtualCamera::installed() const
{
    if (!QFile::exists(dllPath()))
        return false;
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CLASSES_ROOT, registration, 0, KEY_READ, &key) != ERROR_SUCCESS)
        return false;
    RegCloseKey(key);
    return true;
}

bool VirtualCamera::start(QSize size, QString &error)
{
    stop();
    if (!installed()) {
        error = QObject::tr("The ANDY Cam camera is not installed: run build.bat again and accept the administrator prompt.");
        return false;
    }
    if (!library)
        library = LoadLibraryW(reinterpret_cast<const wchar_t *>(QDir::toNativeSeparators(dllPath()).utf16()));
    using Create = void *(__cdecl *)(int, int, float);
    const auto create = library ? reinterpret_cast<Create>(symbol(library, "scCreateCamera")) : nullptr;
    deleteCamera = library ? reinterpret_cast<void (*)(void *)>(symbol(library, "scDeleteCamera")) : nullptr;
    sendFrame = library ? reinterpret_cast<void (*)(void *, const void *)>(symbol(library, "scSendFrame")) : nullptr;
    if (!create || !deleteCamera || !sendFrame) {
        error = QObject::tr("The ANDY Cam camera could not be loaded: run build.bat again.");
        return false;
    }
    // A frame rate of 0: every frame goes out at once, paced by the camera itself.
    camera = create(size.width(), size.height(), 0.0f);
    if (!camera) {
        error = QObject::tr("Another program is already sending to the ANDY Cam camera.");
        return false;
    }
    frameSize = size;
    return true;
}

void VirtualCamera::send(const QImage &frame)
{
    if (!camera || frame.isNull())
        return;
    QImage picture = frame.size() == frameSize ? frame : frame.scaled(frameSize, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    picture = picture.convertToFormat(QImage::Format_BGR888);
    const qsizetype row = qsizetype(frameSize.width()) * 3;
    if (picture.bytesPerLine() == row) {
        sendFrame(camera, picture.constBits());
        return;
    }
    QByteArray packed(row * frameSize.height(), Qt::Uninitialized);
    for (int y = 0; y < frameSize.height(); ++y)
        memcpy(packed.data() + row * y, picture.constScanLine(y), size_t(row));
    sendFrame(camera, packed.constData());
}

void VirtualCamera::stop()
{
    if (camera && deleteCamera)
        deleteCamera(camera);
    camera = nullptr;
}

#else
// Other systems have no ANDY Cam camera: the window works, nothing goes out.
VirtualCamera::~VirtualCamera() = default;
bool VirtualCamera::installed() const { return false; }
bool VirtualCamera::start(QSize, QString &error)
{
    error = QObject::tr("The virtual camera exists on Windows only.");
    return false;
}
void VirtualCamera::send(const QImage &) {}
void VirtualCamera::stop() {}
#endif
