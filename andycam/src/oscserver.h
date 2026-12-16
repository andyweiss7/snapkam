#pragma once

#include <QByteArray>
#include <QHostAddress>
#include <QList>
#include <QObject>
#include <QString>
#include <QUdpSocket>
#include <QVariantList>

#include <functional>

// One OSC message: its address and its arguments (int, qint64, float, double,
// string, bool; a blob comes as a QByteArray, nil as an invalid QVariant).
struct OscMessage {
    QString address;
    QVariantList arguments;
};

// Reads an OSC packet: a message, or a bundle of messages and bundles (whose
// time tags are ignored: everything is done on arrival). A malformed packet
// gives what was read before the fault, which may be nothing.
QList<OscMessage> parseOscPacket(const QByteArray &packet);

// Builds an OSC message packet, for the tests and for answering.
QByteArray buildOscMessage(const QString &address, const QVariantList &arguments = {});

// Listens for OSC over UDP, by default on 127.0.0.1:9010 (the port the Snap
// Camera OSC controller used, so the same senders work unchanged).
// Each message is handed to `onMessage` on the thread that owns the server.
class OscServer {
public:
    OscServer();
    std::function<void(const OscMessage &)> onMessage;
    // Stops any earlier listening first. False, with `error` set, when the port is taken.
    bool listen(const QHostAddress &host, quint16 port, QString &error);
    void stop();
    bool listening() const { return socket.state() == QAbstractSocket::BoundState; }
    QString where() const;

private:
    void readPending();
    QUdpSocket socket;
};
