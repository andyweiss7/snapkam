// ANDY Cam: the camera, a face filter, and a virtual camera for OBS.

#include "controller.h"
#include "facetracker.h"
#include "girlfilter.h"

#include <QAction>
#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QFontDatabase>
#include <QLinearGradient>
#include <QLocalServer>
#include <QLocalSocket>
#include <QMenu>
#include <QPainter>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSystemTrayIcon>
#include <QTimer>

#include <chrono>
#include <cstdio>

namespace {
QIcon appIcon()
{
    QPixmap mark(64, 64);
    mark.fill(Qt::transparent);
    QPainter paint(&mark);
    paint.setRenderHint(QPainter::Antialiasing);
    QLinearGradient tones(0, 0, 64, 0);
    tones.setColorAt(0, QColor("#8b5cf6"));
    tones.setColorAt(1, QColor("#ec4899"));
    paint.setPen(Qt::NoPen);
    paint.setBrush(tones);
    paint.drawEllipse(QRectF(2, 2, 60, 60));
    paint.setBrush(QColor("#08090c"));
    paint.setPen(QPen(Qt::white, 5));
    paint.drawEllipse(QRectF(19, 19, 26, 26));
    paint.end();
    return QIcon(mark);
}

void bringUp(QQuickWindow *window)
{
    window->show();
    if (window->windowState() & Qt::WindowMinimized)
        window->showNormal();
    window->raise();
    window->requestActivate();
}
} // namespace

int main(int argc, char **argv)
{
    QApplication app(argc, argv); // QApplication, not QGuiApplication: the tray icon's menu needs it
    app.setApplicationName("ANDY Cam");
    app.setOrganizationName("ANDY Cam");
    app.setWindowIcon(appIcon());

    QCommandLineParser parser;
    parser.addHelpOption();
    parser.addOption({"minimized", "Start in the tray, without showing the window."});
    parser.addOption({"models", "The folder of the face models.", "folder",
                      QDir(QCoreApplication::applicationDirPath()).filePath("models")});
    parser.addOption({"still", "Use a picture instead of a camera (for testing).", "picture"});
    parser.addOption({"check", "Check face tracking on a picture, print where it runs, and quit.", "picture"});
    parser.process(app);

    if (parser.isSet("check")) {
        // Used by build.bat and the tests: 0 when the models load, 1 otherwise.
        FaceTracker tracker;
        std::string error;
        if (!tracker.load(parser.value("models").toStdString(), error)) {
            std::printf("Face tracking: NOT LOADED (%s)\n", error.c_str());
            return 1;
        }
        std::printf("Face tracking: %s\n", tracker.device().c_str());
        if (!tracker.gpu())
            std::printf("Graphics card not used: %s\n", tracker.gpuProblem().c_str());
        QImage picture = QImage(parser.value("check")).convertToFormat(QImage::Format_RGB32);
        if (picture.isNull())
            return 0;
        const View view{picture.bits(), picture.width(), picture.height(), int(picture.bytesPerLine())};
        TrackTimes times;
        for (int run = 0; run < 20; ++run) // the first runs warm the graphics card up
            tracker.track(view, &times);
        tracker.forget();
        const auto points = tracker.track(view, &times);
        std::printf("Face: %s · find %.1f ms · 106 points %.1f ms\n", points ? "found" : "none", times.detectMs,
                    times.pointsMs);
        if (points) {
            const auto start = std::chrono::steady_clock::now();
            applyGirl(view, *points, Look{});
            std::printf("Girl drawing: %.1f ms\n",
                        std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
        }
        std::fflush(stdout);
        return 0;
    }

    // One ANDY Cam at a time: starting it again shows the window of the one already running.
    const QString instanceName = QStringLiteral("ANDY Cam - %1")
                                     .arg(qEnvironmentVariable("USERNAME", qEnvironmentVariable("USER")));
    {
        QLocalSocket running;
        running.connectToServer(instanceName);
        if (running.waitForConnected(500)) {
            running.write("show\n");
            running.waitForBytesWritten(500);
            return 0;
        }
    }
    QLocalServer instance;
    QLocalServer::removeServer(instanceName); // left behind by a run that crashed
    instance.setSocketOptions(QLocalServer::UserAccessOption);
    instance.listen(instanceName);

    QFontDatabase::addApplicationFont(":/fonts/Bricolage.ttf");
    QQuickStyle::setStyle("Material");

    Controller controller(parser.value("models"));
    if (parser.isSet("still"))
        controller.useStill(QImage(parser.value("still")));

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("backend", &controller);
    // For pictures of the window: ANDYCAM_PAGE=settings opens that page.
    engine.rootContext()->setContextProperty("startPage", qEnvironmentVariable("ANDYCAM_PAGE"));
    engine.load(QUrl("qrc:/qml/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());

    // ANDYCAM_SCREENSHOT=FILE.png saves a picture of the window after a few seconds and quits.
    const QString screenshot = qEnvironmentVariable("ANDYCAM_SCREENSHOT");
    const int screenshotDelay = qEnvironmentVariableIntValue("ANDYCAM_SCREENSHOT_DELAY");
    if (!screenshot.isEmpty())
        QTimer::singleShot(screenshotDelay > 0 ? screenshotDelay : 5000, &app, [window, screenshot] {
            window->grabWindow().save(screenshot);
            QCoreApplication::quit();
        });

    QObject::connect(&instance, &QLocalServer::newConnection, window, [&instance, window] {
        while (QLocalSocket *other = instance.nextPendingConnection())
            QObject::connect(other, &QLocalSocket::disconnected, other, &QObject::deleteLater);
        bringUp(window);
    });

    // The icon by the clock: a click shows or hides the window; its menu turns the virtual
    // camera on or off, and quits.
    std::unique_ptr<QSystemTrayIcon> tray;
    QMenu trayMenu;
    if (Controller::trayAvailable() && screenshot.isEmpty()) {
        tray = std::make_unique<QSystemTrayIcon>(appIcon());
        QAction *show = trayMenu.addAction(QObject::tr("Show ANDY Cam"));
        QAction *virtualAction = trayMenu.addAction(QString());
        trayMenu.addSeparator();
        QAction *quit = trayMenu.addAction(QObject::tr("Quit ANDY Cam"));
        QSystemTrayIcon *icon = tray.get();
        auto label = [virtualAction, &controller, icon] {
            const bool on = controller.virtualOn();
            virtualAction->setText(on ? QObject::tr("Turn the virtual camera off") : QObject::tr("Turn the virtual camera on"));
            icon->setToolTip(on ? QObject::tr("ANDY Cam · virtual camera on") : QObject::tr("ANDY Cam · virtual camera off"));
        };
        label();
        QObject::connect(&controller, &Controller::virtualChanged, virtualAction, label);
        QObject::connect(show, &QAction::triggered, window, [window] { bringUp(window); });
        QObject::connect(virtualAction, &QAction::triggered, &controller, &Controller::toggleVirtual);
        QObject::connect(quit, &QAction::triggered, &app, [window] {
            window->setProperty("quitting", true);
            QCoreApplication::quit();
        });
        QObject::connect(icon, &QSystemTrayIcon::activated, window, [window](QSystemTrayIcon::ActivationReason why) {
            if (why != QSystemTrayIcon::Trigger && why != QSystemTrayIcon::DoubleClick)
                return;
            if (window->isVisible() && window->visibility() != QWindow::Minimized)
                window->hide();
            else
                bringUp(window);
        });
        tray->setContextMenu(&trayMenu);
        tray->show();
        app.setQuitOnLastWindowClosed(false);
    }
    window->setProperty("hasTray", bool(tray));

    // The window is made hidden (Main.qml): started minimized, it never flashes on screen.
    const bool minimized = (parser.isSet("minimized") || controller.startMinimized()) && screenshot.isEmpty();
    if (!minimized)
        window->show();
    else if (!tray)
        window->showMinimized();

    // The virtual camera is on from the start.
    controller.startVirtual();
    return app.exec();
}
