#include "oscserver.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QUdpSocket>
#include <QtEndian>
#include <cstdio>

static int failures = 0;
static void check(bool ok, const char *what)
{
    if (!ok) {
        ++failures;
        fprintf(stderr, "FAILED: %s\n", what);
    }
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);

    // The Snap Camera controller's messages: an id in the address, or as an argument.
    {
        const auto read = parseOscPacket(buildOscMessage("/snapcam/favorite/58162070881"));
        check(read.size() == 1 && read[0].address == "/snapcam/favorite/58162070881" && read[0].arguments.isEmpty(),
              "an address alone");
    }
    {
        const auto read = parseOscPacket(buildOscMessage("/snapcam/lens", {QStringLiteral("59344330890")}));
        check(read.size() == 1 && read[0].arguments.value(0).toString() == "59344330890", "a string argument");
    }
    {
        const auto read = parseOscPacket(buildOscMessage("/snapcam/lens", {qint64(59344330890)}));
        check(read.size() == 1 && read[0].arguments.value(0).toLongLong() == 59344330890, "an int64 argument");
    }
    {
        const auto read = parseOscPacket(buildOscMessage("/snapcam/effect/glitch-storm/amount", {0.25, 3, true}));
        check(read.size() == 1 && qAbs(read[0].arguments.value(0).toDouble() - 0.25) < 1e-6 &&
                  read[0].arguments.value(1).toInt() == 3 && read[0].arguments.value(2).toBool(),
              "float, int and true");
    }
    // An address padded to exactly four bytes ("/abc" + four nulls).
    {
        const auto read = parseOscPacket(buildOscMessage("/abc", {QStringLiteral("x")}));
        check(read.size() == 1 && read[0].address == "/abc" && read[0].arguments.value(0).toString() == "x", "padding");
    }
    // A bundle of two messages, and a bundle inside it.
    {
        const QByteArray one = buildOscMessage("/snapcam/clear");
        const QByteArray two = buildOscMessage("/snapcam/random", {1});
        auto element = [](const QByteArray &content) {
            char size[4];
            qToBigEndian<quint32>(quint32(content.size()), size);
            return QByteArray(size, 4) + content;
        };
        const QByteArray head = QByteArray("#bundle\0", 8) + QByteArray(8, '\0');
        const QByteArray inner = head + element(two);
        const QByteArray bundle = head + element(one) + element(inner);
        const auto read = parseOscPacket(bundle);
        check(read.size() == 2 && read[0].address == "/snapcam/clear" && read[1].address == "/snapcam/random",
              "nested bundles");
    }
    // Faults: nothing is read, nothing crashes.
    check(parseOscPacket(QByteArray()).isEmpty(), "an empty packet");
    check(parseOscPacket(QByteArray("abc\0", 4)).isEmpty(), "no leading slash");
    check(parseOscPacket(QByteArray("/abc", 4)).isEmpty(), "no terminator");
    {
        QByteArray truncated = buildOscMessage("/snapcam/lens", {QStringLiteral("123")});
        truncated.chop(4);
        check(parseOscPacket(truncated).isEmpty(), "a cut string argument");
    }
    {
        QByteArray huge = QByteArray("#bundle\0", 8) + QByteArray(8, '\0');
        char size[4];
        qToBigEndian<quint32>(0x7ffffff0u, size);
        huge += QByteArray(size, 4);
        check(parseOscPacket(huge).isEmpty(), "a bundle element longer than the packet");
    }

    // Over UDP, as a sender would.
    {
        OscServer server;
        QString error;
        quint16 port = 0;
        for (quint16 candidate = 39010; candidate < 39060 && !server.listening(); ++candidate)
            if (server.listen(QHostAddress::LocalHost, candidate, error))
                port = candidate;
        check(port != 0, "listens on a free port");
        OscServer second;
        check(!second.listen(QHostAddress::LocalHost, port, error), "a second listener on the same port is refused");
        QList<OscMessage> got;
        server.onMessage = [&](const OscMessage &message) { got.append(message); };
        QUdpSocket sender;
        sender.writeDatagram(buildOscMessage("/snapcam/favorite/60315420898"), QHostAddress::LocalHost, port);
        QElapsedTimer clock;
        clock.start();
        while (got.isEmpty() && clock.elapsed() < 2000)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
        check(got.size() == 1 && got[0].address == "/snapcam/favorite/60315420898", "a datagram arrives");
    }

    if (failures == 0)
        printf("oscserver: all checks passed\n");
    return failures == 0 ? 0 : 1;
}
