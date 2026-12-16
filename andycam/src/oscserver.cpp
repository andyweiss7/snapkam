#include "oscserver.h"

#include <QNetworkDatagram>
#include <QtEndian>

#include <cstring>

namespace {

constexpr int mostDepth = 8; // bundles inside bundles

struct Reader {
    const QByteArray &data;
    int at = 0;
    int end = 0;
    bool failed = false;

    // Written so that a huge `count` from the packet cannot overflow.
    bool has(qint64 count) const { return !failed && count >= 0 && at <= end && count <= qint64(end) - at; }

    QString string()
    {
        const int start = at;
        while (at < end && data.at(at) != '\0')
            ++at;
        if (at >= end) {
            failed = true;
            return {};
        }
        const QString text = QString::fromUtf8(data.constData() + start, at - start);
        at = start + ((at - start) / 4 + 1) * 4; // the terminator and padding to four bytes
        if (at > end)
            failed = true;
        return text;
    }
    quint32 word()
    {
        if (!has(4)) {
            failed = true;
            return 0;
        }
        const quint32 value = qFromBigEndian<quint32>(data.constData() + at);
        at += 4;
        return value;
    }
    quint64 longWord()
    {
        if (!has(8)) {
            failed = true;
            return 0;
        }
        const quint64 value = qFromBigEndian<quint64>(data.constData() + at);
        at += 8;
        return value;
    }
};

void readElement(const QByteArray &data, int start, int end, int depth, QList<OscMessage> &out);

void readMessage(const QByteArray &data, int start, int end, QList<OscMessage> &out)
{
    Reader in{data, start, end};
    OscMessage message;
    message.address = in.string();
    if (in.failed || !message.address.startsWith('/'))
        return;
    // A message without a type tag string (old senders) has no arguments.
    if (in.at >= end) {
        out.append(message);
        return;
    }
    const QString tags = in.string();
    if (in.failed || !tags.startsWith(','))
        return;
    for (int i = 1; i < tags.size(); ++i) {
        switch (tags.at(i).toLatin1()) {
        case 'i':
            message.arguments.append(qint32(in.word()));
            break;
        case 'h':
            message.arguments.append(qint64(in.longWord()));
            break;
        case 'f': {
            const quint32 bits = in.word();
            float value;
            std::memcpy(&value, &bits, sizeof value);
            message.arguments.append(double(value));
            break;
        }
        case 'd': {
            const quint64 bits = in.longWord();
            double value;
            std::memcpy(&value, &bits, sizeof value);
            message.arguments.append(value);
            break;
        }
        case 's':
        case 'S':
            message.arguments.append(in.string());
            break;
        case 'c':
            message.arguments.append(QString(QChar(char32_t(in.word()))));
            break;
        case 'b': {
            const qint32 size = qint32(in.word());
            if (!in.has(size))
                return;
            message.arguments.append(data.mid(in.at, size));
            in.at += (size + 3) / 4 * 4;
            break;
        }
        case 't': // time tag
            message.arguments.append(qint64(in.longWord()));
            break;
        case 'r': // colour
        case 'm': // MIDI
            message.arguments.append(qint64(in.word()));
            break;
        case 'T':
            message.arguments.append(true);
            break;
        case 'F':
            message.arguments.append(false);
            break;
        case 'N':
        case 'I':
            message.arguments.append(QVariant());
            break;
        default: // array brackets and unknown tags: the rest cannot be read safely
            return;
        }
        if (in.failed)
            return;
    }
    out.append(message);
}

void readElement(const QByteArray &data, int start, int end, int depth, QList<OscMessage> &out)
{
    if (end - start < 4 || depth > mostDepth)
        return;
    if (end - start >= 16 && std::memcmp(data.constData() + start, "#bundle\0", 8) == 0) {
        Reader in{data, start + 16, end}; // past "#bundle" and the time tag
        while (in.has(4)) {
            const qint32 size = qint32(in.word());
            if (size <= 0 || size % 4 != 0 || !in.has(size))
                return;
            readElement(data, in.at, in.at + size, depth + 1, out);
            in.at += size;
        }
        return;
    }
    readMessage(data, start, end, out);
}

void appendString(QByteArray &out, const QByteArray &text)
{
    out.append(text);
    out.append('\0');
    while (out.size() % 4)
        out.append('\0');
}

} // namespace

QList<OscMessage> parseOscPacket(const QByteArray &packet)
{
    QList<OscMessage> out;
    if (packet.size() % 4 == 0)
        readElement(packet, 0, int(packet.size()), 0, out);
    return out;
}

QByteArray buildOscMessage(const QString &address, const QVariantList &arguments)
{
    QByteArray tags(",");
    QByteArray body;
    for (const QVariant &value : arguments) {
        char word[8];
        switch (value.typeId()) {
        case QMetaType::Bool:
            tags.append(value.toBool() ? 'T' : 'F');
            break;
        case QMetaType::Int:
            tags.append('i');
            qToBigEndian<quint32>(quint32(value.toInt()), word);
            body.append(word, 4);
            break;
        case QMetaType::LongLong:
            tags.append('h');
            qToBigEndian<quint64>(quint64(value.toLongLong()), word);
            body.append(word, 8);
            break;
        case QMetaType::Float:
        case QMetaType::Double: {
            tags.append('f');
            const float number = value.toFloat();
            quint32 bits;
            std::memcpy(&bits, &number, sizeof bits);
            qToBigEndian<quint32>(bits, word);
            body.append(word, 4);
            break;
        }
        default:
            tags.append('s');
            appendString(body, value.toString().toUtf8());
            break;
        }
    }
    QByteArray out;
    appendString(out, address.toUtf8());
    appendString(out, tags);
    out.append(body);
    return out;
}

OscServer::OscServer()
{
    QObject::connect(&socket, &QUdpSocket::readyRead, &socket, [this] { readPending(); });
}

bool OscServer::listen(const QHostAddress &host, quint16 port, QString &error)
{
    stop();
    // No address sharing: a second listener (an old Snap Camera controller, or
    // another SnapKam) would otherwise take some of the messages silently.
    if (!socket.bind(host, port, QAbstractSocket::DontShareAddress)) {
        error = socket.errorString();
        return false;
    }
    return true;
}

void OscServer::stop()
{
    if (socket.state() != QAbstractSocket::UnconnectedState)
        socket.close();
}

QString OscServer::where() const
{
    return listening() ? QStringLiteral("%1:%2").arg(socket.localAddress().toString()).arg(socket.localPort()) : QString();
}

void OscServer::readPending()
{
    while (socket.hasPendingDatagrams()) {
        const QNetworkDatagram datagram = socket.receiveDatagram(64 * 1024);
        for (const OscMessage &message : parseOscPacket(datagram.data()))
            if (onMessage)
                onMessage(message);
    }
}
