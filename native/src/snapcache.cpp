#include "snapcache.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QtEndian>
#include <algorithm>

namespace {

const QRegularExpression &lensNumber()
{
    static const QRegularExpression digits(QStringLiteral("\\A[0-9]{6,20}\\z"));
    return digits;
}

// A Qt network disk cache file: qint32 magic 0xe8, qint32 cache version, qint32 stream version,
// then the address as a QByteArray (qint32 length, bytes). Returns the address, empty if the
// file is not one.
QString cachedAddress(const QByteArray &file)
{
    if (file.size() < 16 || qFromBigEndian<qint32>(file.constData()) != 0xe8)
        return {};
    const qint32 length = qFromBigEndian<qint32>(file.constData() + 12);
    if (length <= 0 || length > 8192 || 16 + qint64(length) > file.size())
        return {};
    return QString::fromUtf8(file.mid(16, length));
}

// The content of a cache file: a picture is found by its signature; text may be stored
// zlib-compressed (qCompress: a 4-byte length, then a zlib stream starting 0x78).
QImage pictureIn(const QByteArray &file)
{
    struct Signature { const char *bytes; int size; };
    const Signature signatures[] = {{"\x89PNG\r\n\x1a\n", 8}, {"\xff\xd8\xff", 3}, {"RIFF", 4}, {"GIF8", 4}};
    for (const Signature &signature : signatures) {
        qsizetype at = file.indexOf(QByteArray(signature.bytes, signature.size), 16);
        while (at >= 0) {
            QImage image;
            if (image.loadFromData(file.mid(at)) && !image.isNull())
                return image;
            at = file.indexOf(QByteArray(signature.bytes, signature.size), at + 1);
            if (at > 4096)
                break; // the content starts right after the header
        }
    }
    return {};
}

QByteArray textIn(const QByteArray &file)
{
    // Uncompressed: from the first { or [ that starts a JSON document.
    for (const char start : {'{', '['}) {
        const qsizetype at = file.indexOf(start, 16);
        if (at >= 0 && at < 8192) {
            const QByteArray text = file.mid(at);
            if (!QJsonDocument::fromJson(text).isNull())
                return text;
        }
    }
    // Compressed: try each zlib header near the start.
    for (const char *header : {"\x78\x9c", "\x78\xda", "\x78\x01", "\x78\x5e"}) {
        qsizetype at = file.indexOf(QByteArray(header, 2), 16);
        int tries = 0;
        while (at >= 4 && tries++ < 4) {
            const QByteArray plain = qUncompress(file.mid(at - 4));
            if (!plain.isEmpty())
                return plain;
            at = file.indexOf(QByteArray(header, 2), at + 1);
        }
    }
    return {};
}

void collect(const QJsonValue &value, SnapCacheFinds &finds, QHash<QString, QStringList> &pictureAddresses, int depth)
{
    if (depth > 16)
        return;
    if (value.isArray()) {
        for (const QJsonValue &item : value.toArray())
            collect(item, finds, pictureAddresses, depth + 1);
        return;
    }
    if (!value.isObject())
        return;
    const QJsonObject object = value.toObject();
    QString id;
    for (const char *key : {"lens_id", "lensId", "id", "lensID"}) {
        const QString text = object.value(QLatin1String(key)).toVariant().toString().trimmed();
        if (lensNumber().match(text).hasMatch()) {
            id = text;
            break;
        }
    }
    if (!id.isEmpty()) {
        for (const char *key : {"lens_name", "lensName", "name", "title", "display_name"}) {
            const QString name = object.value(QLatin1String(key)).toString().trimmed();
            if (!name.isEmpty() && name.size() <= 80 && name != id) {
                if (!finds.names.contains(id))
                    finds.names.insert(id, name);
                break;
            }
        }
        // The square icon first, as Snap Camera's grid showed, then other preview pictures.
        for (const char *key : {"icon_url", "iconUrl", "icon", "thumbnail_media_poster_url", "thumbnail_url",
                                "thumbnailUrl", "preview_url", "image_url", "thumbnail", "preview"}) {
            const QString address = object.value(QLatin1String(key)).toString().trimmed();
            if (!address.isEmpty() && !pictureAddresses[id].contains(address))
                pictureAddresses[id].append(address);
        }
    }
    for (auto it = object.begin(); it != object.end(); ++it)
        if (it.value().isObject() || it.value().isArray())
            collect(it.value(), finds, pictureAddresses, depth + 1);
}

bool saveThumbnail(const QImage &picture, const QString &path)
{
    if (picture.isNull() || picture.width() < 16 || picture.height() < 16)
        return false;
    const int side = std::min(picture.width(), picture.height());
    return picture.copy((picture.width() - side) / 2, (picture.height() - side) / 2, side, side)
        .scaled(256, 256, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
        .convertToFormat(QImage::Format_RGB888)
        .save(path, "JPG", 88);
}

} // namespace

SnapCacheFinds readSnapCache(const QStringList &roots, const QString &skip, const QString &thumbnailDir,
                             const QStringList &wanted)
{
    SnapCacheFinds finds;
    QHash<QString, QStringList> pictureAddresses; // Lens number -> picture addresses
    QHash<QString, QString> cachedFiles;          // address -> cache file
    QHash<QString, QString> plainPictures;        // file name, lower case -> file
    const QString skipped = QDir::cleanPath(skip) + "/";
    QSet<QString> seen;
    for (const QString &root : roots) {
        if (!QFileInfo(root).isDir())
            continue;
        QDirIterator it(root, QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
        while (it.hasNext() && finds.filesRead < 60000) {
            const QString path = QDir::cleanPath(it.next());
            if (path.startsWith(skipped) || seen.contains(path))
                continue;
            seen.insert(path);
            const QFileInfo info = it.fileInfo();
            if (info.size() > 30 * 1024 * 1024)
                continue;
            const QString suffix = info.suffix().toLower();
            if (suffix == "png" || suffix == "jpg" || suffix == "jpeg" || suffix == "webp") {
                plainPictures.insert(info.fileName().toLower(), path);
                plainPictures.insert(info.completeBaseName().toLower(), path);
                continue;
            }
            const bool cacheFile = suffix == "d";
            const bool textFile = suffix == "json" || suffix == "txt";
            if (!cacheFile && !textFile)
                continue;
            QFile file(path);
            if (!file.open(QIODevice::ReadOnly))
                continue;
            ++finds.filesRead;
            if (textFile) {
                const QByteArray data = file.readAll();
                const QJsonDocument document = QJsonDocument::fromJson(data);
                if (!document.isNull())
                    collect(document.isArray() ? QJsonValue(document.array()) : QJsonValue(document.object()),
                            finds, pictureAddresses, 0);
                continue;
            }
            const QByteArray head = file.read(16 + 8192);
            const QString address = cachedAddress(head);
            if (address.isEmpty())
                continue;
            cachedFiles.insert(address, path);
            // Text answers (Snap's lists of Lenses) are read now; pictures only when wanted.
            const QString lower = address.toLower();
            const bool picture = lower.contains(".png") || lower.contains(".jpg") || lower.contains(".jpeg") ||
                                 lower.contains(".webp") || lower.contains("/png/") || lower.contains("/jpg/");
            if (!picture) {
                file.seek(0);
                const QByteArray text = textIn(file.readAll());
                const QJsonDocument document = QJsonDocument::fromJson(text);
                if (!document.isNull())
                    collect(document.isArray() ? QJsonValue(document.array()) : QJsonValue(document.object()),
                            finds, pictureAddresses, 0);
            }
        }
    }

    if (thumbnailDir.isEmpty()) // names only: no pictures wanted
        return finds;
    QDir().mkpath(thumbnailDir);
    for (const QString &id : wanted) {
        const QString target = QDir(thumbnailDir).filePath(id + ".jpg");
        if (QFile::exists(target))
            continue;
        QImage picture;
        for (const QString &address : pictureAddresses.value(id)) {
            const QString cached = cachedFiles.value(address);
            if (!cached.isEmpty()) {
                QFile file(cached);
                if (file.open(QIODevice::ReadOnly))
                    picture = pictureIn(file.readAll());
            }
            if (picture.isNull()) {
                const QString name = QUrl(address).fileName().toLower();
                if (!name.isEmpty() && plainPictures.contains(name))
                    picture.load(plainPictures.value(name));
            }
            if (!picture.isNull())
                break;
        }
        // A picture file named by the Lens's number.
        if (picture.isNull() && plainPictures.contains(id))
            picture.load(plainPictures.value(id));
        if (saveThumbnail(picture, target))
            finds.pictures.insert(id, target);
    }
    return finds;
}
