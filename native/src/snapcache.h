#pragma once

#include <QHash>
#include <QString>
#include <QStringList>

// What Snap Camera left in its own folders about the Lenses: their names and their preview
// pictures. Snap Camera downloaded both from Snap's servers and kept them in Qt's network disk
// cache (files ending in .d: a small header with the address, then the content), and some
// builds keep plain JSON or picture files. Nothing is downloaded here.
struct SnapCacheFinds {
    QHash<QString, QString> names;    // Lens number -> name
    QHash<QString, QString> pictures; // Lens number -> picture file written into thumbnailDir
    int filesRead = 0;
};

// Looks through `roots` (folders, searched down), leaving out `skip` (the Lens folder itself).
// Pictures are written as thumbnailDir/<number>.jpg, 256 x 256, for numbers in `wanted` that
// have none there yet.
SnapCacheFinds readSnapCache(const QStringList &roots, const QString &skip, const QString &thumbnailDir,
                             const QStringList &wanted);
