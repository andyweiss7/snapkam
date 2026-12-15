import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts
import QtMultimedia

// SnapKam: the picture on the left, a narrow rail of pages on the right edge of it, and the
// page itself: the Lenses of Snap Camera's cache, the effects, and the settings.
ApplicationWindow {
    id: window
    visible: true
    width: 1280
    height: 760
    minimumWidth: 900
    minimumHeight: 520
    title: backend.lensName.length > 0 ? qsTr("%1 · SnapKam").arg(backend.lensName) : "SnapKam"
    color: bg
    Material.theme: Material.Dark
    Material.accent: accent
    Material.background: raised
    Material.foreground: ink
    font.family: face.status === FontLoader.Ready ? face.name : "sans-serif"
    font.pixelSize: 13

    FontLoader { id: face; source: "qrc:/fonts/Bricolage.ttf" }

    // ---- Colours: a dark control-room look ----
    readonly property color bg: "#0b0c10"
    readonly property color panel: "#121419"
    readonly property color raised: "#1a1d24"
    readonly property color hover: "#232733"
    readonly property color line: "#2a2f3a"
    readonly property color ink: "#eceef3"
    readonly property color quiet: "#8a91a0"
    readonly property color faint: "#5b6170"
    readonly property color accent: "#a78bfa"
    readonly property color onAir: "#ef4444"
    readonly property color good: "#34d399"
    readonly property color warn: "#fbbf24"

    // ---- State ----
    property string page: "lenses"          // lenses, effects, settings
    property string shelf: "all"            // all, favorites, recent
    property int sourceIndex: 0
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var currentLens: backend.lenses.find(lens => lens.path === backend.lensPath)
    readonly property bool currentFavorite: currentLens !== undefined && backend.favoriteIds.indexOf(currentLens.id) >= 0
    readonly property var shownLenses: {
        let list = shelf === "favorites" ? byIds(backend.favoriteIds)
                 : shelf === "recent" ? byIds(backend.recentIds)
                 : backend.lenses
        if (query.length > 0)
            list = list.filter(lens => lens.name.toLowerCase().indexOf(query) >= 0 || lens.id.indexOf(query) >= 0)
        return list
    }
    readonly property var wheres: [qsTr("Tout"), qsTr("Personne"), qsTr("Fond")]

    function byIds(ids) {
        const known = {}
        for (const lens of backend.lenses)
            known[lens.id] = lens
        return ids.map(id => known[id]).filter(lens => lens !== undefined)
    }
    function wear(lens) {
        if (lens.path === backend.lensPath)
            backend.clearLens()
        else
            backend.loadLens(lens.path, lens.name)
    }
    function surprise() {
        const from = shownLenses.length > 1 ? shownLenses : backend.lenses
        const pool = from.filter(lens => lens.path !== backend.lensPath)
        if (pool.length > 0) {
            const lens = pool[Math.floor(Math.random() * pool.length)]
            backend.loadLens(lens.path, lens.name)
        }
    }
    function sendTouch(point, phase) {
        const shown = preview.contentRect
        if (shown.width > 0 && shown.height > 0)
            backend.touchLens((point.x - shown.x) / shown.width, (point.y - shown.y) / shown.height, phase)
    }
    // A colour of its own for a Lens without a picture yet, from its id.
    function hue(id) {
        let h = 0
        for (let i = 0; i < id.length; ++i)
            h = (h * 31 + id.charCodeAt(i)) % 360
        return h / 360
    }
    property bool touchMoved: false

    onVisibilityChanged: backend.previewVisible = window.visibility !== Window.Minimized && window.visibility !== Window.Hidden

    Settings {
        category: "interface"
        property alias page: window.page
        property alias shelf: window.shelf
    }

    // ---- Small parts ----
    component Pill: AbstractButton {
        id: pill
        property bool selected: false
        property color tone: window.accent
        hoverEnabled: true
        implicitHeight: 30
        implicitWidth: pillText.implicitWidth + 26
        background: Rectangle {
            radius: height / 2
            color: pill.selected ? Qt.alpha(pill.tone, 0.18) : pill.hovered ? window.hover : "transparent"
            border.width: 1
            border.color: pill.selected ? pill.tone : window.line
        }
        contentItem: Label {
            id: pillText
            text: pill.text
            font.pixelSize: 12
            font.weight: pill.selected ? Font.DemiBold : Font.Normal
            color: pill.selected ? window.ink : window.quiet
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    component Button2: AbstractButton {
        id: btn
        property bool primary: false
        property color tone: window.accent
        hoverEnabled: true
        implicitHeight: 34
        implicitWidth: btnText.implicitWidth + 28
        opacity: enabled ? 1 : 0.45
        background: Rectangle {
            radius: 8
            color: btn.primary ? (btn.hovered ? Qt.lighter(btn.tone, 1.1) : btn.tone) : btn.hovered ? window.hover : window.raised
            border.width: btn.primary ? 0 : 1
            border.color: window.line
        }
        contentItem: Label {
            id: btnText
            text: btn.text
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: btn.primary ? "#14101f" : window.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    component SectionHead: Label {
        font.pixelSize: 11
        font.weight: Font.Bold
        font.letterSpacing: 1.4
        font.capitalization: Font.AllUppercase
        color: window.faint
        topPadding: 14
        bottomPadding: 2
    }
    component Card: Rectangle {
        default property alias content: cardColumn.data
        property alias spacing: cardColumn.spacing
        width: parent ? parent.width : 300
        implicitHeight: cardColumn.implicitHeight + 28
        radius: 12
        color: window.raised
        border.width: 1
        border.color: window.line
        Column {
            id: cardColumn
            x: 14
            y: 14
            width: parent.width - 28
            spacing: 12
        }
    }
    // A setting that is on or off: its name, a line saying what it does, and the switch.
    component Toggle: Item {
        id: toggle
        property alias text: toggleName.text
        property alias detail: toggleDetail.text
        property bool checked: false
        signal toggled(bool on)
        width: parent ? parent.width : 300
        implicitHeight: Math.max(toggleText.implicitHeight, 26)
        Column {
            id: toggleText
            anchors.left: parent.left
            anchors.right: knob.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Label { id: toggleName; width: parent.width; color: window.ink; font.pixelSize: 13; wrapMode: Text.Wrap }
            Label {
                id: toggleDetail
                visible: text.length > 0
                width: parent.width
                color: window.quiet
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
        }
        Rectangle {
            id: knob
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 22
            radius: 11
            color: toggle.checked ? window.accent : window.line
            Behavior on color { ColorAnimation { duration: 120 } }
            Rectangle {
                width: 16
                height: 16
                radius: 8
                y: 3
                x: toggle.checked ? parent.width - width - 3 : 3
                color: toggle.checked ? "#14101f" : window.ink
                Behavior on x { NumberAnimation { duration: 120 } }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: toggle.toggled(!toggle.checked)
        }
    }
    // A choice among a few values, shown as pills on one row.
    component Choice: Column {
        id: choice
        property alias text: choiceName.text
        property alias detail: choiceDetail.text
        property var options: []        // [{ label, value }]
        property var value
        signal chosen(var value)
        width: parent ? parent.width : 300
        spacing: 6
        Label { id: choiceName; color: window.ink; font.pixelSize: 13 }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: choice.options
                Pill {
                    required property var modelData
                    text: modelData.label
                    selected: modelData.value === choice.value
                    onClicked: choice.chosen(modelData.value)
                }
            }
        }
        Label {
            id: choiceDetail
            visible: text.length > 0
            width: parent.width
            color: window.quiet
            font.pixelSize: 11
            wrapMode: Text.Wrap
        }
    }
    component RailButton: AbstractButton {
        id: rail
        property string glyph
        property bool selected: false
        hoverEnabled: true
        implicitWidth: 72
        implicitHeight: 64
        background: Item {
            Rectangle {
                anchors.fill: parent
                anchors.margins: 6
                radius: 12
                color: rail.selected ? Qt.alpha(window.accent, 0.16) : rail.hovered ? window.hover : "transparent"
            }
            Rectangle {
                visible: rail.selected
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: 26
                radius: 2
                color: window.accent
            }
        }
        contentItem: Column {
            spacing: 3
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rail.glyph
                font.pixelSize: 20
                color: rail.selected ? window.accent : window.quiet
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rail.text
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: rail.selected ? window.ink : window.quiet
            }
        }
    }

    // =====================================================================
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ---- The picture ----
        Rectangle {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "#000000"
            clip: true

            VideoOutput {
                id: preview
                anchors.fill: parent
                anchors.topMargin: 56
                anchors.bottomMargin: 64
                fillMode: VideoOutput.PreserveAspectFit
            }
            Label {
                anchors.centerIn: preview
                visible: !backend.previewEnabled
                horizontalAlignment: Text.AlignHCenter
                color: window.faint
                font.pixelSize: 14
                text: qsTr("Aperçu coupé pour économiser le processeur.\nOBS reçoit toujours l’image.")
            }
            DragHandler {
                target: null
                onActiveChanged: {
                    if (active) {
                        window.touchMoved = true
                        sendTouch(centroid.pressPosition, 0)
                    } else {
                        sendTouch(centroid.position, 2)
                    }
                }
                onCentroidChanged: if (active) sendTouch(centroid.position, 1)
            }
            TapHandler {
                onPressedChanged: if (pressed) window.touchMoved = false
                onTapped: eventPoint => {
                    if (window.touchMoved)
                        return
                    const shown = preview.contentRect
                    if (shown.width > 0 && shown.height > 0)
                        backend.tapLens((eventPoint.position.x - shown.x) / shown.width,
                                        (eventPoint.position.y - shown.y) / shown.height)
                    if (backend.lensLook.length > 0)
                        backend.nextLensLook()
                }
            }

            // Top bar: the Lens on, and what can be done with it.
            Rectangle {
                id: topBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 56
                color: window.bg
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: window.line }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 12
                    spacing: 10
                    Label {
                        text: "SNAPKAM"
                        font.pixelSize: 15
                        font.weight: Font.ExtraBold
                        font.letterSpacing: 2
                        color: window.ink
                    }
                    Rectangle { width: 1; height: 22; color: window.line }
                    Column {
                        Layout.fillWidth: true
                        spacing: 1
                        Label {
                            width: parent.width
                            text: backend.importing ? qsTr("Chargement…")
                                  : backend.lensName.length > 0 ? backend.lensName : qsTr("Aucune Lens")
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            color: backend.lensName.length > 0 ? window.ink : window.quiet
                            elide: Text.ElideRight
                        }
                        Label {
                            width: parent.width
                            visible: text.length > 0
                            text: [window.currentLens ? "#" + window.currentLens.id : "",
                                   backend.effectName.length > 0 ? qsTr("Effets : %1").arg(backend.effectName) : "",
                                   backend.lensLook].filter(t => t.length > 0).join("  ·  ")
                            font.pixelSize: 11
                            color: window.quiet
                            elide: Text.ElideRight
                        }
                    }
                    Button2 {
                        visible: window.currentLens !== undefined
                        text: window.currentFavorite ? "★" : "☆"
                        implicitWidth: 38
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: window.currentFavorite ? qsTr("Retirer des favoris") : qsTr("Ajouter aux favoris")
                        onClicked: backend.toggleFavorite(window.currentLens.id)
                    }
                    Button2 {
                        visible: backend.lensNeedsPhoto
                        text: qsTr("Photo…")
                        onClicked: photoDialog.open()
                    }
                    Button2 {
                        text: "🎲"
                        implicitWidth: 38
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: qsTr("Lens au hasard (Ctrl+R)")
                        onClicked: window.surprise()
                    }
                    Button2 {
                        visible: backend.lensName.length > 0
                        text: qsTr("Retirer")
                        onClicked: backend.clearLens()
                    }
                }
            }

            // The Lens's own caption ("OPEN YOUR MOUTH").
            Rectangle {
                anchors.horizontalCenter: preview.horizontalCenter
                anchors.bottom: preview.bottom
                anchors.bottomMargin: 30
                visible: backend.lensHintVisible
                radius: 12
                color: "#cc0b0c10"
                implicitWidth: hintLabel.implicitWidth + 36
                implicitHeight: hintLabel.implicitHeight + 18
                Label {
                    id: hintLabel
                    anchors.centerIn: parent
                    text: backend.lensHint
                    color: "white"
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
            }

            // Bottom bar: the virtual camera, the camera source and the state of things.
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 64
                color: window.bg
                Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: window.line }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12
                    AbstractButton {
                        id: onAirButton
                        hoverEnabled: true
                        implicitHeight: 40
                        implicitWidth: onAirRow.implicitWidth + 32
                        onClicked: backend.toggleOutput()
                        ToolTip.visible: hovered
                        ToolTip.delay: 500
                        ToolTip.text: backend.publishing ? qsTr("OBS reçoit l’image de la caméra « SnapKam ». Cliquer pour arrêter.")
                                                         : qsTr("Envoyer l’image à la caméra virtuelle « SnapKam » (pour OBS)")
                        background: Rectangle {
                            radius: 10
                            color: backend.publishing ? (onAirButton.hovered ? "#b91c1c" : "#991b1b")
                                                      : (onAirButton.hovered ? window.hover : window.raised)
                            border.width: 1
                            border.color: backend.publishing ? window.onAir : window.line
                        }
                        contentItem: Item {
                            Row {
                                id: onAirRow
                                anchors.centerIn: parent
                                spacing: 10
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: backend.publishing ? "white" : window.faint
                                    SequentialAnimation on opacity {
                                        running: backend.publishing
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.35; duration: 700 }
                                        NumberAnimation { to: 1; duration: 700 }
                                    }
                                }
                                Label {
                                    text: backend.publishing ? qsTr("CAMÉRA VIRTUELLE ACTIVE") : qsTr("Démarrer la caméra virtuelle")
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    font.letterSpacing: backend.publishing ? 1 : 0
                                    color: "white"
                                }
                            }
                        }
                    }
                    ComboBox {
                        id: sourceBox
                        Layout.preferredWidth: 230
                        model: backend.sources
                        currentIndex: window.sourceIndex
                        onActivated: index => { window.sourceIndex = index; backend.selectSource(index) }
                        Accessible.name: qsTr("Caméra")
                    }
                    Label {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignRight
                        text: toast.text
                        opacity: toast.shown ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 250 } }
                        color: window.quiet
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        implicitWidth: oscText.implicitWidth + 20
                        implicitHeight: 24
                        radius: 12
                        color: "transparent"
                        border.width: 1
                        border.color: backend.oscStatus.indexOf("OSC actif") === 0 ? Qt.alpha(window.good, 0.6) : window.line
                        Label {
                            id: oscText
                            anchors.centerIn: parent
                            text: backend.oscStatus.indexOf("OSC actif") === 0 ? "OSC " + backend.oscStatus.split(":").pop() : qsTr("OSC coupé")
                            font.pixelSize: 11
                            color: backend.oscStatus.indexOf("OSC actif") === 0 ? window.good : window.quiet
                        }
                        ToolTip.visible: oscHover.hovered
                        ToolTip.text: backend.oscStatus
                        HoverHandler { id: oscHover }
                    }
                }
            }
            // Messages show for a few seconds in the bottom bar.
            QtObject {
                id: toast
                property string text: ""
                property bool shown: false
                function say(message) {
                    if (!message || message.length === 0)
                        return
                    text = message
                    shown = true
                    toastTimer.restart()
                }
            }
            Timer { id: toastTimer; interval: 6000; onTriggered: toast.shown = false }
            Connections {
                target: backend
                function onStatusChanged() { toast.say(backend.status) }
                function onImportChanged() { toast.say(backend.importStatus) }
                function onEffectStatusChanged() { toast.say(backend.effectStatus) }
            }
        }

        // ---- The rail ----
        Rectangle {
            Layout.preferredWidth: 72
            Layout.fillHeight: true
            color: window.bg
            Rectangle { anchors.left: parent.left; width: 1; height: parent.height; color: window.line }
            Column {
                anchors.top: parent.top
                anchors.topMargin: 8
                width: parent.width
                RailButton { text: qsTr("Lenses"); glyph: "◉"; selected: window.page === "lenses"; onClicked: window.page = "lenses" }
                RailButton { text: qsTr("Effets"); glyph: "✦"; selected: window.page === "effects"; onClicked: window.page = "effects" }
                RailButton { text: qsTr("Réglages"); glyph: "⚙"; selected: window.page === "settings"; onClicked: window.page = "settings" }
            }
        }

        // ---- The page ----
        Rectangle {
            Layout.preferredWidth: Math.round(Math.min(460, Math.max(340, window.width * 0.32)))
            Layout.fillHeight: true
            color: window.panel

            // ============ LENSES ============
            Item {
                id: lensesPage
                anchors.fill: parent
                visible: window.page === "lenses"

                Column {
                    id: lensesHead
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 12
                    Row {
                        width: parent.width
                        Label {
                            text: qsTr("Lenses")
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            color: window.ink
                        }
                        Item { width: 10; height: 1 }
                        Label {
                            anchors.baseline: parent.children[0].baseline
                            text: qsTr("%1 dans le cache Snap Camera").arg(backend.lenses.length)
                            font.pixelSize: 12
                            color: window.quiet
                        }
                    }
                    TextField {
                        id: search
                        width: parent.width
                        placeholderText: qsTr("Chercher un nom ou un numéro…")
                        selectByMouse: true
                        Accessible.name: placeholderText
                        Keys.onEscapePressed: text = ""
                    }
                    Row {
                        spacing: 6
                        Pill { text: qsTr("Toutes · %1").arg(backend.lenses.length); selected: window.shelf === "all"; onClicked: window.shelf = "all" }
                        Pill { text: qsTr("★ Favoris · %1").arg(window.byIds(backend.favoriteIds).length); selected: window.shelf === "favorites"; onClicked: window.shelf = "favorites" }
                        Pill { text: qsTr("Récentes"); selected: window.shelf === "recent"; onClicked: window.shelf = "recent" }
                    }
                }

                GridView {
                    id: grid
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: lensesHead.bottom
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 12
                    anchors.leftMargin: 12
                    anchors.rightMargin: 4
                    clip: true
                    readonly property int across: Math.max(2, Math.floor(width / 118))
                    cellWidth: Math.floor((width - 8) / across)
                    cellHeight: cellWidth + 30
                    model: window.shownLenses
                    cacheBuffer: 400
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property bool current: modelData.path === backend.lensPath
                        readonly property bool favorite: backend.favoriteIds.indexOf(modelData.id) >= 0
                        width: grid.cellWidth
                        height: grid.cellHeight
                        Rectangle {
                            id: picture
                            x: 4
                            y: 4
                            width: parent.width - 8
                            height: width
                            radius: 12
                            clip: true
                            color: Qt.hsla(window.hue(tile.modelData.id), 0.45, 0.22, 1)
                            border.width: tile.current ? 2 : 1
                            border.color: tile.current ? window.accent : tileMouse.containsMouse ? window.quiet : window.line
                            Label {
                                anchors.centerIn: parent
                                visible: tile.modelData.thumbnail.length === 0
                                width: parent.width - 16
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                text: tile.modelData.named ? tile.modelData.name : tile.modelData.id
                                font.pixelSize: tile.modelData.named ? 13 : 11
                                font.weight: Font.Bold
                                color: Qt.hsla(window.hue(tile.modelData.id), 0.6, 0.82, 1)
                            }
                            Image {
                                anchors.fill: parent
                                anchors.margins: tile.current ? 2 : 1
                                visible: tile.modelData.thumbnail.length > 0
                                source: tile.modelData.thumbnail
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 192
                                sourceSize.height: 192
                            }
                            Rectangle {
                                visible: tile.favorite
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 6
                                width: 22
                                height: 22
                                radius: 11
                                color: "#b30b0c10"
                                Label { anchors.centerIn: parent; text: "★"; color: window.warn; font.pixelSize: 12 }
                            }
                            Rectangle {
                                visible: tile.current
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                anchors.margins: 6
                                width: onLabel.implicitWidth + 12
                                height: 18
                                radius: 9
                                color: window.accent
                                Label { id: onLabel; anchors.centerIn: parent; text: qsTr("ACTIVE"); font.pixelSize: 9; font.weight: Font.Bold; color: "#14101f" }
                            }
                        }
                        Label {
                            anchors.top: picture.bottom
                            anchors.topMargin: 4
                            x: 6
                            width: parent.width - 12
                            // Under a picture, the name; under a tile that shows the name already, the number.
                            text: tile.modelData.thumbnail.length > 0 ? tile.modelData.name : "#" + tile.modelData.id
                            elide: Text.ElideRight
                            font.pixelSize: 11
                            color: tile.current ? window.ink : tile.modelData.thumbnail.length > 0 ? window.quiet : window.faint
                        }
                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    lensMenu.lens = tile.modelData
                                    lensMenu.popup()
                                } else {
                                    window.wear(tile.modelData)
                                }
                            }
                        }
                        ToolTip.visible: tileMouse.containsMouse
                        ToolTip.delay: 700
                        ToolTip.text: qsTr("%1\n#%2 · clic droit pour renommer").arg(tile.modelData.name).arg(tile.modelData.id)
                    }
                }
                Column {
                    anchors.centerIn: grid
                    width: grid.width - 40
                    spacing: 10
                    visible: window.shownLenses.length === 0
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: window.quiet
                        text: !backend.lensFolderFound ? qsTr("Le dossier des Lenses est introuvable :\n%1").arg(backend.lensFolder)
                              : window.query.length > 0 ? qsTr("Aucune Lens ne correspond à « %1 ».").arg(search.text.trim())
                              : window.shelf === "favorites" ? qsTr("Pas encore de favoris. Clic droit sur une Lens, ou ★ en haut.")
                              : window.shelf === "recent" ? qsTr("Les Lenses portées apparaîtront ici.")
                              : qsTr("Aucune Lens dans ce dossier.")
                    }
                    Button2 {
                        visible: !backend.lensFolderFound
                        anchors.horizontalCenter: parent.horizontalCenter
                        primary: true
                        text: qsTr("Choisir le dossier…")
                        onClicked: folderDialog.open()
                    }
                }
            }

            // ============ EFFECTS ============
            Flickable {
                id: effectsPage
                anchors.fill: parent
                visible: window.page === "effects"
                clip: true
                contentHeight: effectsColumn.height + 32
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: effectsColumn
                    x: 16
                    y: 16
                    width: effectsPage.width - 32
                    spacing: 10
                    Row {
                        width: parent.width
                        Label { text: qsTr("Effets"); font.pixelSize: 22; font.weight: Font.Bold; color: window.ink }
                        Item { width: 10; height: 1 }
                        Label {
                            anchors.baseline: parent.children[0].baseline
                            text: qsTr("%1 sur %2 actifs").arg(backend.effectLayers.length).arg(backend.mostEffects)
                            font.pixelSize: 12
                            color: window.quiet
                        }
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        color: window.quiet
                        font.pixelSize: 12
                        text: qsTr("Des filtres qui se posent par-dessus la Lens. Clic pour activer, clic à nouveau pour couper.")
                    }
                    // The effects on, each with where it goes and how strong.
                    Repeater {
                        model: backend.effectLayers
                        Card {
                            id: layerCard
                            required property var modelData
                            spacing: 8
                            Item {
                                width: parent.width
                                height: 24
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: layerCard.modelData.name
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: window.ink
                                }
                                Pill {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: 24
                                    text: qsTr("Couper")
                                    onClicked: backend.toggleEffect(layerCard.modelData.id)
                                }
                            }
                            Row {
                                spacing: 6
                                Repeater {
                                    model: window.wheres
                                    Pill {
                                        required property string modelData
                                        required property int index
                                        implicitHeight: 26
                                        text: modelData
                                        selected: layerCard.modelData.where === index
                                        onClicked: backend.setEffectWhere(layerCard.modelData.id, index)
                                    }
                                }
                            }
                            Slider {
                                width: parent.width
                                from: 0
                                to: 1
                                value: layerCard.modelData.amount
                                onPressedChanged: if (!pressed) backend.setEffectAmount(layerCard.modelData.id, value)
                                Accessible.name: qsTr("Intensité de %1").arg(layerCard.modelData.name)
                            }
                        }
                    }
                    Button2 {
                        visible: backend.effectLayers.length > 1
                        text: qsTr("Tout couper")
                        onClicked: backend.clearEffects()
                    }
                    SectionHead { text: qsTr("Tous les effets") }
                    Flow {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: backend.effects
                            Pill {
                                required property var modelData
                                readonly property bool on: backend.effectLayers.some(layer => layer.id === modelData.id)
                                implicitHeight: 34
                                text: modelData.name
                                selected: on
                                enabled: on || backend.effectLayers.length < backend.mostEffects
                                onClicked: backend.toggleEffect(modelData.id)
                            }
                        }
                    }
                    Button2 {
                        text: qsTr("Ouvrir mon dossier d’effets")
                        onClicked: backend.openEffectsFolder()
                    }
                }
            }

            // ============ SETTINGS ============
            Flickable {
                id: settingsPage
                anchors.fill: parent
                visible: window.page === "settings"
                clip: true
                contentHeight: settingsColumn.height + 40
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: settingsColumn
                    x: 16
                    y: 16
                    width: settingsPage.width - 32
                    spacing: 10
                    Label { text: qsTr("Réglages"); font.pixelSize: 22; font.weight: Font.Bold; color: window.ink }

                    SectionHead { text: qsTr("Caméra") }
                    Card {
                        Column {
                            width: parent.width
                            spacing: 6
                            Label { text: qsTr("Source"); color: window.ink; font.pixelSize: 13 }
                            ComboBox {
                                width: parent.width
                                model: backend.sources
                                currentIndex: window.sourceIndex
                                onActivated: index => { window.sourceIndex = index; backend.selectSource(index) }
                            }
                            Label {
                                visible: backend.cameraFormat.length > 0 && window.sourceIndex > 0
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: backend.cameraFormat
                                color: window.quiet
                                font.pixelSize: 11
                            }
                        }
                        Toggle {
                            text: qsTr("Miroir")
                            detail: qsTr("Retourne l’image gauche-droite, dans l’aperçu et pour OBS.")
                            checked: backend.mirror
                            onToggled: on => backend.mirror = on
                        }
                        Toggle {
                            text: qsTr("Rouvrir cette caméra au démarrage")
                            checked: backend.autoCamera
                            onToggled: on => backend.autoCamera = on
                        }
                    }

                    SectionHead { text: qsTr("Suivi du visage") }
                    Card {
                        Toggle {
                            text: qsTr("NVIDIA Maxine (carte graphique RTX)")
                            detail: qsTr("L’IA de NVIDIA trouve le visage sur la carte graphique au lieu du processeur. Il faut le « NVIDIA AR SDK » installé. Le gain processeur complet arrive à la Lens suivante.")
                            checked: backend.maxineEnabled
                            onToggled: on => backend.maxineEnabled = on
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            font.pixelSize: 11
                            color: backend.maxineReady ? window.good : (backend.maxineEnabled ? window.warn : window.quiet)
                            text: backend.maxineStatus
                        }
                    }

                    SectionHead { text: qsTr("Performance (processeur)") }
                    Card {
                        Choice {
                            text: qsTr("Résolution de travail")
                            detail: backend.processingHeight !== backend.activeHeight
                                    ? qsTr("Prise en compte au prochain démarrage.")
                                    : qsTr("La Cam Link envoie du 1080p ; SnapKam le réduit à cette taille dès l’arrivée, en une seule passe. 720p est le bon compromis ; 540p soulage encore le processeur.")
                            options: [{ label: "1080p", value: 1080 }, { label: "720p", value: 720 },
                                      { label: "540p", value: 540 }, { label: "360p", value: 360 }]
                            value: backend.processingHeight
                            onChosen: v => backend.processingHeight = v
                        }
                        Button2 {
                            visible: backend.processingHeight !== backend.activeHeight
                            primary: true
                            text: qsTr("Redémarrer SnapKam maintenant")
                            onClicked: backend.restartApp()
                        }
                        Choice {
                            text: qsTr("Images par seconde (maximum)")
                            detail: qsTr("Moins d’images = moins de calcul. 30 suffit pour une webcam de stream ; 20 ou 15 si le PC peine.")
                            options: [{ label: qsTr("Caméra"), value: 0 }, { label: "30", value: 30 }, { label: "25", value: 25 },
                                      { label: "20", value: 20 }, { label: "15", value: 15 }]
                            value: backend.maxFps
                            onChosen: v => backend.maxFps = v
                        }
                        Toggle {
                            text: qsTr("Aperçu dans la fenêtre")
                            detail: qsTr("Coupé, SnapKam n’affiche plus l’image mais OBS la reçoit toujours. L’aperçu s’arrête aussi tout seul quand la fenêtre est réduite.")
                            checked: backend.previewEnabled
                            onToggled: on => backend.previewEnabled = on
                        }
                    }

                    SectionHead { text: qsTr("Caméra virtuelle") }
                    Card {
                        Toggle {
                            text: qsTr("Démarrer automatiquement")
                            detail: qsTr("Active la caméra « SnapKam » dès l’ouverture, pour qu’OBS la trouve toujours prête.")
                            checked: backend.autoOutput
                            onToggled: on => backend.autoOutput = on
                        }
                        Button2 {
                            visible: !backend.windowsCamera
                            text: qsTr("Choisir le périphérique…")
                            enabled: !backend.publishing
                            onClicked: deviceDialog.open()
                        }
                    }

                    SectionHead { text: qsTr("Lenses") }
                    Card {
                        Column {
                            width: parent.width
                            spacing: 4
                            Label { text: qsTr("Dossier du cache Snap Camera"); color: window.ink; font.pixelSize: 13 }
                            Label {
                                width: parent.width
                                wrapMode: Text.WrapAnywhere
                                text: backend.lensFolder
                                color: backend.lensFolderFound ? window.quiet : window.warn
                                font.pixelSize: 11
                            }
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: backend.lensFolderFound ? qsTr("%1 Lenses trouvées. Les noms viennent du favorites.json du contrôleur Snap Camera ; renomme les autres avec un clic droit.").arg(backend.lenses.length)
                                                              : qsTr("Dossier introuvable.")
                                color: window.quiet
                                font.pixelSize: 11
                            }
                        }
                        Row {
                            spacing: 8
                            Button2 { text: qsTr("Changer…"); onClicked: folderDialog.open() }
                            Button2 { text: qsTr("Actualiser"); onClicked: backend.rescanLenses() }
                        }
                        Toggle {
                            text: qsTr("Démarrer sans Lens")
                            detail: qsTr("Sinon, la dernière Lens portée revient au lancement.")
                            checked: backend.startWithoutLens
                            onToggled: on => backend.startWithoutLens = on
                        }
                        // Face Lenses need the face model, downloaded once.
                        Column {
                            visible: !backend.lensResourcesReady
                            width: parent.width
                            spacing: 8
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                color: window.warn
                                font.pixelSize: 12
                                text: qsTr("Les Lenses qui suivent le visage ont besoin du modèle de visage (téléchargement unique).")
                            }
                            ProgressBar {
                                width: parent.width
                                visible: backend.fetchingResources
                                indeterminate: backend.resourceProgress < 0
                                value: Math.max(0, backend.resourceProgress)
                            }
                            Label {
                                width: parent.width
                                visible: backend.resourceStatus.length > 0
                                wrapMode: Text.Wrap
                                color: window.quiet
                                font.pixelSize: 11
                                text: backend.resourceStatus
                            }
                            Button2 {
                                primary: !backend.fetchingResources
                                text: backend.fetchingResources ? qsTr("Arrêter") : qsTr("Télécharger")
                                onClicked: backend.fetchingResources ? backend.cancelLensResources() : backend.fetchLensResources()
                            }
                        }
                    }

                    SectionHead { text: qsTr("Télécommande OSC") }
                    Card {
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: backend.oscStatus
                            color: backend.oscStatus.indexOf("OSC actif") === 0 ? window.good : window.warn
                            font.pixelSize: 12
                        }
                        Row {
                            spacing: 10
                            Label { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Port"); color: window.ink }
                            SpinBox {
                                id: oscPortBox
                                from: 0
                                to: 65535
                                editable: true
                                value: backend.oscPortSetting
                                textFromValue: (v, locale) => String(v)
                                valueFromText: (text, locale) => parseInt(text) || 0
                            }
                        }
                        Toggle {
                            id: oscRemoteToggle
                            text: qsTr("Accepter les autres appareils du réseau")
                            detail: qsTr("Pour piloter depuis un téléphone ou un autre PC. Sinon, seulement depuis ce PC.")
                            checked: backend.oscRemote
                            onToggled: on => checked = on
                        }
                        Row {
                            spacing: 8
                            Button2 {
                                primary: true
                                text: qsTr("Appliquer")
                                onClicked: backend.setOsc(oscPortBox.value, oscRemoteToggle.checked)
                            }
                            Button2 { text: qsTr("Ouvrir favorites.json"); onClicked: backend.openFavoritesFolder() }
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.Wrap
                            color: window.quiet
                            font.pixelSize: 11
                            text: qsTr("Mêmes adresses que ton contrôleur Snap Camera : /snapcam/favorite/<numéro>, /snapcam/lens, /snapcam/clear, /snapcam/random, /snapcam/next, /snapcam/previous. Port 0 = OSC coupé.")
                        }
                    }

                    SectionHead { text: qsTr("Démarrage") }
                    Card {
                        Toggle {
                            text: qsTr("Démarrer la fenêtre réduite")
                            checked: backend.startMinimized
                            onToggled: on => backend.startMinimized = on
                        }
                    }
                    Label {
                        topPadding: 8
                        text: qsTr("SnapKam %1").arg(backend.appVersion)
                        color: window.faint
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    // ---- Menus and dialogs ----
    Menu {
        id: lensMenu
        property var lens: null
        MenuItem {
            text: lensMenu.lens && lensMenu.lens.path === backend.lensPath ? qsTr("Retirer") : qsTr("Porter")
            onTriggered: window.wear(lensMenu.lens)
        }
        MenuItem {
            text: lensMenu.lens && backend.favoriteIds.indexOf(lensMenu.lens.id) >= 0 ? qsTr("Retirer des favoris") : qsTr("Ajouter aux favoris")
            onTriggered: backend.toggleFavorite(lensMenu.lens.id)
        }
        MenuItem {
            text: qsTr("Renommer…")
            onTriggered: { renameField.text = lensMenu.lens.named ? lensMenu.lens.name : ""; renameDialog.lens = lensMenu.lens; renameDialog.open() }
        }
        MenuItem {
            text: qsTr("Refaire la vignette")
            enabled: lensMenu.lens && lensMenu.lens.path === backend.lensPath
            onTriggered: backend.takeThumbnail()
        }
    }
    Dialog {
        id: renameDialog
        property var lens: null
        anchors.centerIn: parent
        modal: true
        title: qsTr("Renommer la Lens #%1").arg(lens ? lens.id : "")
        standardButtons: Dialog.Ok | Dialog.Cancel
        onOpened: renameField.forceActiveFocus()
        onAccepted: backend.renameLens(lens.id, renameField.text)
        TextField {
            id: renameField
            width: 360
            placeholderText: qsTr("Nom (vide = nom d’origine)")
            selectByMouse: true
            onAccepted: renameDialog.accept()
        }
    }
    FolderDialog {
        id: folderDialog
        title: qsTr("Dossier cache\\lenses de Snap Camera")
        onAccepted: backend.setLensFolder(selectedFolder)
    }
    FileDialog {
        id: photoDialog
        title: qsTr("Choisir une photo pour cette Lens")
        nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.webp *.bmp)")]
        onAccepted: backend.chooseLensPhoto(selectedFile)
    }
    Dialog {
        id: deviceDialog
        anchors.centerIn: parent
        title: qsTr("Périphérique de caméra virtuelle")
        modal: true
        standardButtons: Dialog.Close
        ColumnLayout {
            spacing: 10
            ComboBox {
                visible: backend.outputDevices.length > 0
                Layout.preferredWidth: 420
                model: backend.outputDeviceNames
                currentIndex: Math.max(0, backend.outputDevices.indexOf(backend.outputDevice))
                onActivated: backend.outputDevice = backend.outputDevices[currentIndex]
            }
            Label {
                Layout.preferredWidth: 420
                wrapMode: Text.Wrap
                text: qsTr("Pour créer un périphérique pour SnapKam :")
            }
            TextArea {
                Layout.preferredWidth: 420
                readOnly: true
                selectByMouse: true
                font.family: "monospace"
                text: backend.createDeviceCommand()
            }
        }
    }

    Shortcut { sequences: [StandardKey.Quit]; onActivated: Qt.quit() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { window.page = "lenses"; search.forceActiveFocus() } }
    Shortcut { sequence: "Ctrl+R"; onActivated: window.surprise() }
    Connections {
        target: backend
        function onPhotoRequested() { photoDialog.open() }
    }
    Component.onCompleted: {
        backend.attach(preview.videoSink)
        window.sourceIndex = startWithPattern ? 0 : backend.autoCamera ? backend.startSource() : (backend.sources.length > 1 ? 1 : 0)
        backend.selectSource(window.sourceIndex)
        backend.restoreLastLens()
        if (startTab !== "")
            window.page = startTab
    }
}
