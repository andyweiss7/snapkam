import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia

// ANDY Cam: a narrow bar of pages on the left, the picture in the middle with what is worn above
// it and the virtual camera below, and the page on the right: Lenses, Effects or Settings.
ApplicationWindow {
    id: window
    visible: true
    width: 1360
    height: 800
    minimumWidth: 1000
    minimumHeight: 600
    title: backend.lensName.length > 0 ? qsTr("%1 · ANDY Cam").arg(backend.lensName) : "ANDY Cam"
    color: bg
    Material.theme: Material.Dark
    Material.accent: accent
    Material.background: raised
    Material.foreground: ink
    font.family: face.status === FontLoader.Ready ? face.name : "sans-serif"
    font.pixelSize: 13

    FontLoader { id: face; source: "qrc:/fonts/Bricolage.ttf" }

    // ---- Colours ----
    readonly property color bg: "#07080b"
    readonly property color panel: "#0d0f14"
    readonly property color raised: "#141720"
    readonly property color field: "#10131a"
    readonly property color hover: "#1c2029"
    readonly property color line: "#1f2430"
    readonly property color lineStrong: "#2c3341"
    readonly property color ink: "#f4f5f8"
    readonly property color quiet: "#9aa1b0"
    readonly property color faint: "#5d6473"
    readonly property color accent: "#8b5cf6"
    readonly property color accent2: "#ec4899"
    readonly property color onAir: "#ef4444"
    readonly property color good: "#34d399"
    readonly property color warn: "#fbbf24"

    // ---- Icons (24 x 24 outlines, from Lucide, ISC licence) ----
    readonly property var icons: ({
        lenses: "M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z",
        effects: "M15 4V2 M15 16v-2 M8 9h2 M20 9h2 M17.8 11.8L19 13 M15 9h.01 M17.8 6.2L19 5 M3 21l9-9 M12.2 6.2L11 5",
        settings: "M21 4h-7 M10 4H3 M21 12h-9 M8 12H3 M21 20h-5 M12 20H3 M14 2v4 M8 10v4 M16 18v4",
        star: "M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2z",
        pencil: "M12 20h9 M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z",
        close: "M18 6L6 18 M6 6l12 12",
        search: "M11 3a8 8 0 1 0 0 16a8 8 0 1 0 0-16z M21 21l-4.35-4.35",
        camera: "M23 7l-7 5 7 5V7z M3 5h11a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z",
        live: "M4.9 19.1C1 15.2 1 8.8 4.9 4.9 M7.8 16.2c-2.3-2.3-2.3-6.1 0-8.5 M12 10a2 2 0 1 0 0 4a2 2 0 1 0 0-4z M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5 M19.1 4.9C23 8.8 23 15.1 19.1 19",
        chevron: "M6 9l6 6 6-6",
        photo: "M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z M9 7.5a1.5 1.5 0 1 0 0 3a1.5 1.5 0 1 0 0-3z M21 15l-5-5L5 21",
        check: "M20 6L9 17l-5-5",
        plus: "M12 5v14 M5 12h14",
        remote: "M5 12.55a11 11 0 0 1 14.08 0 M1.42 9a16 16 0 0 1 21.16 0 M8.53 16.11a6 6 0 0 1 6.95 0 M12 20h.01"
    })

    // ---- State ----
    property string page: "lenses"          // lenses, effects, settings
    property string shelf: "all"            // all, favorites, broken
    readonly property int sourceIndex: backend.sourceIndex
    property bool touchMoved: false
    property bool quitting: false            // set by the icon's "Quit": the cross then closes for real
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var currentLens: backend.lenses.find(lens => lens.path === backend.lensPath)
    readonly property bool currentFavorite: currentLens !== undefined && backend.favoriteIds.indexOf(currentLens.id) >= 0
    readonly property bool oscOn: backend.oscStatus.indexOf("OSC on") === 0
    readonly property var shownLenses: {
        let list = shelf === "favorites" ? byIds(backend.favoriteIds)
                 : shelf === "broken" ? byIds(backend.brokenIds)
                 : backend.lenses
        if (query.length > 0)
            list = list.filter(lens => lens.name.toLowerCase().indexOf(query) >= 0 || lens.id.indexOf(query) >= 0)
        return list
    }
    readonly property var wheres: [qsTr("All"), qsTr("Person"), qsTr("Background")]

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
    function askName(lens) {
        renameField.text = lens.named ? lens.name : ""
        renameDialog.lens = lens
        renameDialog.open()
    }
    function sendTouch(point, phase) {
        const shown = preview.contentRect
        if (shown.width > 0 && shown.height > 0)
            backend.touchLens((point.x - shown.x) / shown.width, (point.y - shown.y) / shown.height, phase)
    }
    // A colour of its own for a Lens without a picture, from its number.
    function hue(id) {
        let h = 0
        for (let i = 0; i < id.length; ++i)
            h = (h * 31 + id.charCodeAt(i)) % 360
        return h / 360
    }

    onVisibilityChanged: backend.previewVisible = window.visibility !== Window.Minimized && window.visibility !== Window.Hidden
    onClosing: close => {
        if (backend.closeToTray && !window.quitting) {
            close.accepted = false
            window.hide()
        }
    }

    Settings {
        category: "interface"
        property alias page: window.page
        property alias shelf: window.shelf
    }

    // =====================================================================
    // Parts
    // =====================================================================

    // An outline icon from window.icons.
    component Icon: Item {
        id: icon
        property string name
        property color color: window.ink
        property bool filled: false
        property real stroke: 2
        implicitWidth: 18
        implicitHeight: 18
        Shape {
            x: (icon.width - 24) / 2
            y: (icon.height - 24) / 2
            width: 24
            height: 24
            scale: icon.width / 24
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: icon.color
                strokeWidth: icon.stroke
                fillColor: icon.filled ? icon.color : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: window.icons[icon.name] || "" }
            }
        }
    }

    // A button: text, an icon, or both. `primary` wears the signature gradient; `ghost` has no
    // background until hovered.
    component Btn: AbstractButton {
        id: btn
        property string glyph: ""
        property bool primary: false
        property bool ghost: false
        property bool active: false
        property color glyphColor: btn.primary ? "white" : window.ink
        property bool glyphFilled: false
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        implicitHeight: 36
        implicitWidth: text.length > 0 ? btnRow.implicitWidth + 28 : implicitHeight
        opacity: enabled ? 1 : 0.4
        background: Rectangle {
            radius: 10
            color: btn.ghost ? (btn.hovered ? window.hover : "transparent")
                             : btn.active ? Qt.alpha(window.warn, 0.12)
                             : btn.hovered ? window.hover : window.raised
            border.width: btn.primary || btn.ghost ? 0 : 1
            border.color: btn.active ? Qt.alpha(window.warn, 0.45) : btn.hovered ? window.lineStrong : window.line
            gradient: btn.primary ? btnGradient : null
            Gradient {
                id: btnGradient
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: btn.hovered ? Qt.lighter(window.accent, 1.12) : window.accent }
                GradientStop { position: 1; color: btn.hovered ? Qt.lighter(window.accent2, 1.12) : window.accent2 }
            }
        }
        contentItem: Item {
            Row {
                id: btnRow
                anchors.centerIn: parent
                spacing: 8
                Icon {
                    visible: btn.glyph.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: 17
                    height: 17
                    name: btn.glyph
                    color: btn.glyphColor
                    filled: btn.glyphFilled
                }
                Label {
                    visible: btn.text.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: btn.text
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: btn.primary ? "white" : window.ink
                }
            }
        }
        scale: pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 80 } }
    }

    // A row of choices, one selected, in a single track.
    component Segmented: Rectangle {
        id: seg
        property var options: []     // [{ label, value }]
        property var value
        signal chosen(var value)
        implicitHeight: 34
        implicitWidth: segRow.implicitWidth + 6
        radius: 10
        color: window.field
        border.width: 1
        border.color: window.line
        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: seg.options
                AbstractButton {
                    id: segButton
                    required property var modelData
                    readonly property bool selected: modelData.value === seg.value
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    implicitHeight: 28
                    implicitWidth: segLabel.implicitWidth + 22
                    onClicked: seg.chosen(modelData.value)
                    background: Rectangle {
                        radius: 8
                        color: segButton.selected ? window.hover : segButton.hovered ? window.raised : "transparent"
                        border.width: segButton.selected ? 1 : 0
                        border.color: window.lineStrong
                    }
                    contentItem: Label {
                        id: segLabel
                        text: segButton.modelData.label
                        font.pixelSize: 12
                        font.weight: segButton.selected ? Font.DemiBold : Font.Normal
                        color: segButton.selected ? window.ink : window.quiet
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    // A drop-down list in the app's own style.
    component Select: ComboBox {
        id: select
        implicitHeight: 40
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: 10
            color: select.hovered ? window.hover : window.field
            border.width: 1
            border.color: select.popup.visible ? window.accent : window.line
        }
        contentItem: Label {
            leftPadding: 12
            rightPadding: 32
            text: select.displayText
            font.pixelSize: 13
            color: window.ink
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        indicator: Icon {
            x: select.width - width - 12
            y: (select.height - height) / 2
            width: 16
            height: 16
            name: "chevron"
            color: window.quiet
        }
    }

    // A switch with its name and a line saying what it does.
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
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Label { id: toggleName; width: parent.width; color: window.ink; font.pixelSize: 13; font.weight: Font.Medium; wrapMode: Text.Wrap }
            Label {
                id: toggleDetail
                visible: text.length > 0
                width: parent.width
                color: window.quiet
                font.pixelSize: 11
                lineHeight: 1.15
                wrapMode: Text.Wrap
            }
        }
        Rectangle {
            id: knob
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 42
            height: 24
            radius: 12
            color: window.lineStrong
            gradient: toggle.checked ? knobGradient : null
            Gradient {
                id: knobGradient
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: window.accent }
                GradientStop { position: 1; color: window.accent2 }
            }
            Rectangle {
                width: 18
                height: 18
                radius: 9
                y: 3
                x: toggle.checked ? parent.width - width - 3 : 3
                color: "white"
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: toggle.toggled(!toggle.checked)
        }
    }

    // A labelled choice among a few values.
    component Choice: Column {
        id: choice
        property alias text: choiceName.text
        property alias detail: choiceDetail.text
        property alias options: choiceSeg.options
        property var value
        signal chosen(var value)
        width: parent ? parent.width : 300
        spacing: 8
        Label { id: choiceName; color: window.ink; font.pixelSize: 13; font.weight: Font.Medium }
        Segmented {
            id: choiceSeg
            value: choice.value
            onChosen: v => choice.chosen(v)
        }
        Label {
            id: choiceDetail
            visible: text.length > 0
            width: parent.width
            color: window.quiet
            font.pixelSize: 11
            lineHeight: 1.15
            wrapMode: Text.Wrap
        }
    }

    // A group of settings under a heading.
    component Section: Column {
        id: section
        property alias title: sectionTitle.text
        property string icon: ""
        default property alias content: sectionColumn.data
        width: parent ? parent.width : 300
        spacing: 10
        Row {
            spacing: 8
            Icon { visible: section.icon.length > 0; width: 14; height: 14; name: section.icon; color: window.quiet; anchors.verticalCenter: parent.verticalCenter }
            Label {
                id: sectionTitle
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.3
                font.capitalization: Font.AllUppercase
                color: window.quiet
            }
        }
        Rectangle {
            width: parent.width
            implicitHeight: sectionColumn.implicitHeight + 32
            radius: 14
            color: window.raised
            border.width: 1
            border.color: window.line
            Column {
                id: sectionColumn
                x: 16
                y: 16
                width: parent.width - 32
                spacing: 16
            }
        }
    }

    // A page heading on the right.
    component PageHead: Row {
        property alias title: headTitle.text
        property alias note: headNote.text
        spacing: 10
        Label { id: headTitle; font.pixelSize: 22; font.weight: Font.Bold; color: window.ink }
        Label {
            id: headNote
            anchors.baseline: headTitle.baseline
            font.pixelSize: 12
            color: window.quiet
        }
    }

    // A page in the bar on the left.
    component NavButton: AbstractButton {
        id: nav
        property string glyph
        property bool selected: false
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        implicitWidth: 76
        implicitHeight: 68
        background: Item {
            Rectangle {
                anchors.fill: parent
                anchors.margins: 8
                radius: 14
                color: nav.selected ? Qt.alpha(window.accent, 0.16) : nav.hovered ? window.hover : "transparent"
            }
            Rectangle {
                visible: nav.selected
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: 30
                radius: 2
                gradient: Gradient {
                    GradientStop { position: 0; color: window.accent }
                    GradientStop { position: 1; color: window.accent2 }
                }
            }
        }
        contentItem: Item {
            Column {
                anchors.centerIn: parent
                spacing: 5
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 22
                    height: 22
                    name: nav.glyph
                    color: nav.selected ? window.ink : window.quiet
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: nav.text
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: nav.selected ? window.ink : window.faint
                }
            }
        }
    }

    // =====================================================================
    // Layout
    // =====================================================================
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ---- The bar of pages ----
        Rectangle {
            Layout.preferredWidth: 76
            Layout.fillHeight: true
            color: window.bg
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: window.line }
            // The mark: a lens-like disc in the signature colours.
            Rectangle {
                id: mark
                anchors.horizontalCenter: parent.horizontalCenter
                y: 20
                width: 36
                height: 36
                radius: 18
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: window.accent }
                    GradientStop { position: 1; color: window.accent2 }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    radius: 7.5
                    color: window.bg
                    border.width: 2.5
                    border.color: "white"
                }
            }
            Column {
                anchors.top: mark.bottom
                anchors.topMargin: 22
                width: parent.width
                spacing: 2
                NavButton { text: qsTr("Lenses"); glyph: "lenses"; selected: window.page === "lenses"; onClicked: window.page = "lenses" }
                NavButton { text: qsTr("Effects"); glyph: "effects"; selected: window.page === "effects"; onClicked: window.page = "effects" }
                NavButton { text: qsTr("Settings"); glyph: "settings"; selected: window.page === "settings"; onClicked: window.page = "settings" }
            }
            // At the bottom: OSC, and whether OBS is getting the picture.
            Column {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 20
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 16
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 20
                    height: 20
                    Icon { anchors.fill: parent; name: "remote"; color: window.oscOn ? window.good : window.faint }
                    HoverHandler { id: oscHover }
                    ToolTip.visible: oscHover.hovered
                    ToolTip.text: backend.oscStatus
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 10
                    height: 10
                    radius: 5
                    color: backend.publishing ? window.onAir : window.faint
                    HoverHandler { id: camHover }
                    ToolTip.visible: camHover.hovered
                    ToolTip.text: backend.publishing ? qsTr("Virtual camera on") : qsTr("Virtual camera off")
                }
            }
        }

        // ---- The picture ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // What is worn, and what can be done with it.
            RowLayout {
                id: header
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 24
                anchors.rightMargin: 20
                height: 76
                spacing: 8
                Column {
                    Layout.fillWidth: true
                    spacing: 3
                    Label {
                        width: parent.width
                        text: backend.importing ? qsTr("Loading…")
                              : backend.lensName.length > 0 ? backend.lensName : qsTr("No Lens")
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        color: backend.lensName.length > 0 ? window.ink : window.faint
                        elide: Text.ElideRight
                    }
                    Label {
                        width: parent.width
                        text: [window.currentLens ? "#" + window.currentLens.id : qsTr("Pick a Lens on the right"),
                               backend.effectName.length > 0 ? qsTr("Effects: %1").arg(backend.effectName) : "",
                               backend.lensLook].filter(t => t.length > 0).join("   ·   ")
                        font.pixelSize: 12
                        color: window.quiet
                        elide: Text.ElideRight
                    }
                }
                Btn {
                    visible: window.currentLens !== undefined && !window.currentLens.named
                    primary: true
                    glyph: "pencil"
                    text: qsTr("Name it")
                    onClicked: window.askName(window.currentLens)
                }
                Btn {
                    visible: window.currentLens !== undefined && window.currentLens.named
                    glyph: "pencil"
                    ToolTip.visible: hovered
                    ToolTip.delay: 400
                    ToolTip.text: qsTr("Rename")
                    onClicked: window.askName(window.currentLens)
                }
                Btn {
                    visible: window.currentLens !== undefined
                    glyph: "star"
                    active: window.currentFavorite
                    glyphFilled: window.currentFavorite
                    glyphColor: window.currentFavorite ? window.warn : window.ink
                    ToolTip.visible: hovered
                    ToolTip.delay: 400
                    ToolTip.text: window.currentFavorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                    onClicked: backend.toggleFavorite(window.currentLens.id)
                }
                Btn {
                    visible: backend.lensNeedsPhoto
                    glyph: "photo"
                    text: qsTr("Photo")
                    onClicked: photoDialog.open()
                }
                Btn {
                    visible: backend.lensName.length > 0
                    glyph: "close"
                    ToolTip.visible: hovered
                    ToolTip.delay: 400
                    ToolTip.text: qsTr("Take the Lens off")
                    onClicked: backend.clearLens()
                }
            }

            // The picture itself, in a frame.
            Rectangle {
                id: stage
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: header.bottom
                anchors.bottom: controls.top
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                radius: 18
                color: "#000000"
                border.width: 1
                border.color: backend.publishing ? Qt.alpha(window.onAir, 0.45) : window.line
                clip: true

                VideoOutput {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 1
                    fillMode: VideoOutput.PreserveAspectFit
                }
                Column {
                    anchors.centerIn: parent
                    visible: !backend.previewEnabled
                    spacing: 10
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 30; height: 30; name: "camera"; color: window.faint }
                    Label {
                        horizontalAlignment: Text.AlignHCenter
                        color: window.quiet
                        font.pixelSize: 13
                        text: qsTr("Preview off to save CPU.\nOBS still gets the picture.")
                    }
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
                // On air.
                Rectangle {
                    visible: backend.publishing
                    x: preview.contentRect.x + 16
                    y: preview.contentRect.y + 16
                    width: liveRow.implicitWidth + 22
                    height: 26
                    radius: 13
                    color: "#e6dc2626"
                    Row {
                        id: liveRow
                        anchors.centerIn: parent
                        spacing: 7
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 7
                            height: 7
                            radius: 3.5
                            color: "white"
                        }
                        Label { text: qsTr("LIVE · OBS"); font.pixelSize: 10; font.weight: Font.Black; font.letterSpacing: 1.4; color: "white" }
                    }
                }
                // The Lens's own caption ("OPEN YOUR MOUTH").
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 28
                    visible: backend.lensHintVisible
                    radius: 14
                    color: "#cc000000"
                    implicitWidth: hintLabel.implicitWidth + 40
                    implicitHeight: hintLabel.implicitHeight + 20
                    Label {
                        id: hintLabel
                        anchors.centerIn: parent
                        text: backend.lensHint
                        color: "white"
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                }
                // Messages, for a few seconds.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    width: Math.min(parent.width - 40, toastLabel.implicitWidth + 32)
                    height: 34
                    radius: 17
                    color: "#e60d0f14"
                    border.width: 1
                    border.color: window.lineStrong
                    opacity: toast.shown ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                    Label {
                        id: toastLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 32)
                        text: toast.text
                        color: window.ink
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
            }

            // The virtual camera and the camera.
            RowLayout {
                id: controls
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                height: 84
                spacing: 12
                AbstractButton {
                    id: onAirButton
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    implicitHeight: 50
                    implicitWidth: onAirRow.implicitWidth + 40
                    onClicked: backend.toggleOutput()
                    ToolTip.visible: hovered
                    ToolTip.delay: 500
                    ToolTip.text: backend.publishing ? qsTr("OBS is getting the “ANDY Cam” camera. Click to stop.")
                                                     : qsTr("Send the picture to the “ANDY Cam” camera (for OBS)")
                    background: Rectangle {
                        radius: 14
                        color: backend.publishing ? (onAirButton.hovered ? "#b91c1c" : "#dc2626")
                                                  : (onAirButton.hovered ? window.hover : window.raised)
                        border.width: backend.publishing ? 0 : 1
                        border.color: window.lineStrong
                    }
                    contentItem: Item {
                        Row {
                            id: onAirRow
                            anchors.centerIn: parent
                            spacing: 12
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                height: 22
                                name: "live"
                                color: backend.publishing ? "white" : window.quiet
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Label {
                                    text: qsTr("Virtual camera")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.8
                                    font.capitalization: Font.AllUppercase
                                    color: backend.publishing ? "#fecaca" : window.faint
                                }
                                Label {
                                    text: backend.publishing ? qsTr("On air") : qsTr("Off · click to start")
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: "white"
                                }
                            }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Icon { Layout.preferredWidth: 18; Layout.preferredHeight: 18; name: "camera"; color: window.quiet }
                Select {
                    Layout.preferredWidth: 280
                    model: backend.sources
                    currentIndex: window.sourceIndex
                    onActivated: index => backend.selectSource(index)
                    Accessible.name: qsTr("Camera")
                }
            }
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
            Timer { id: toastTimer; interval: 5000; onTriggered: toast.shown = false }
            Connections {
                target: backend
                function onStatusChanged() { toast.say(backend.status) }
                function onImportChanged() { toast.say(backend.importStatus) }
                function onEffectStatusChanged() { toast.say(backend.effectStatus) }
            }
        }

        // ---- The page ----
        Rectangle {
            Layout.preferredWidth: Math.round(Math.min(480, Math.max(360, window.width * 0.32)))
            Layout.fillHeight: true
            color: window.panel
            Rectangle { anchors.left: parent.left; width: 1; height: parent.height; color: window.line }

            // ============ LENSES ============
            Item {
                anchors.fill: parent
                visible: window.page === "lenses"

                Column {
                    id: lensesHead
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 20
                    anchors.topMargin: 22
                    spacing: 14
                    Item {
                        width: parent.width
                        height: 34
                        PageHead { anchors.verticalCenter: parent.verticalCenter; title: qsTr("Lenses"); note: String(backend.lenses.length) }
                        Btn {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: 32
                            glyph: "plus"
                            text: qsTr("Import")
                            ToolTip.visible: hovered
                            ToolTip.delay: 500
                            ToolTip.text: qsTr("Add Lens files (.lns), or drop them on the window")
                            onClicked: importDialog.open()
                        }
                    }
                    // Search.
                    Rectangle {
                        width: parent.width
                        height: 40
                        radius: 12
                        color: window.field
                        border.width: 1
                        border.color: search.activeFocus ? window.accent : window.line
                        Icon { x: 13; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; name: "search"; color: window.faint }
                        TextField {
                            id: search
                            anchors.left: parent.left
                            anchors.right: clearSearch.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 36
                            placeholderText: qsTr("Search a name or number")
                            placeholderTextColor: window.faint
                            color: window.ink
                            selectByMouse: true
                            background: null
                            font.pixelSize: 13
                            topPadding: 0
                            bottomPadding: 0
                            Keys.onEscapePressed: text = ""
                        }
                        Btn {
                            id: clearSearch
                            visible: search.text.length > 0
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: 32
                            ghost: true
                            glyph: "close"
                            onClicked: search.text = ""
                        }
                    }
                    Segmented {
                        options: {
                            const list = [{ label: qsTr("All"), value: "all" },
                                          { label: qsTr("★ Favorites · %1").arg(window.byIds(backend.favoriteIds).length), value: "favorites" }]
                            if (backend.brokenIds.length > 0)
                                list.push({ label: qsTr("⚠ Crash · %1").arg(backend.brokenIds.length), value: "broken" })
                            return list
                        }
                        value: window.shelf
                        onChosen: v => window.shelf = v
                    }
                }

                GridView {
                    id: grid
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: lensesHead.bottom
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 14
                    anchors.leftMargin: 16
                    anchors.rightMargin: 8
                    clip: true
                    readonly property int across: Math.max(2, Math.floor(width / 136))
                    cellWidth: Math.floor((width - 8) / across)
                    cellHeight: Math.round(cellWidth * 1.16)
                    model: window.shownLenses
                    cacheBuffer: 600
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property bool current: modelData.path === backend.lensPath
                        readonly property bool favorite: backend.favoriteIds.indexOf(modelData.id) >= 0
                        readonly property bool pictured: modelData.thumbnail.length > 0
                        readonly property bool broken: backend.brokenIds.indexOf(modelData.id) >= 0
                        readonly property real tint: window.hue(modelData.id)
                        width: grid.cellWidth
                        height: grid.cellHeight
                        Rectangle {
                            id: picture
                            x: 4
                            y: 4
                            width: parent.width - 8
                            height: parent.height - 8
                            radius: 16
                            clip: true
                            color: window.raised
                            gradient: tile.pictured ? null : tileGradient
                            Gradient {
                                id: tileGradient
                                GradientStop { position: 0; color: Qt.hsla(tile.tint, 0.55, 0.30, 1) }
                                GradientStop { position: 1; color: Qt.hsla((tile.tint + 0.12) % 1, 0.50, 0.11, 1) }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: -14
                                visible: !tile.pictured
                                text: tile.modelData.named
                                      ? tile.modelData.name.split(/\s+/).filter(w => w.length > 0).slice(0, 2).map(w => w[0].toUpperCase()).join("")
                                      : "?"
                                font.pixelSize: 30
                                font.weight: Font.Black
                                color: Qt.hsla(tile.tint, 0.7, 0.85, 0.9)
                            }
                            Image {
                                anchors.fill: parent
                                visible: tile.pictured
                                source: tile.modelData.thumbnail
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 240
                                sourceSize.height: 240
                            }
                            // The name, always, over a dark fade at the bottom.
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: nameColumn.implicitHeight + 30
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "#00000000" }
                                    GradientStop { position: 0.5; color: "#b3000000" }
                                    GradientStop { position: 1; color: "#eb000000" }
                                }
                                Column {
                                    id: nameColumn
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 10
                                    spacing: 1
                                    Label {
                                        width: parent.width
                                        text: tile.modelData.named ? tile.modelData.name : qsTr("Unnamed")
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.italic: !tile.modelData.named
                                        color: tile.modelData.named ? "white" : "#c8cbd4"
                                    }
                                    Label {
                                        width: parent.width
                                        text: "#" + tile.modelData.id
                                        font.pixelSize: 9
                                        color: "#9aa0ad"
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            Rectangle {
                                visible: tile.favorite
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 7
                                width: 24
                                height: 24
                                radius: 12
                                color: "#99000000"
                                Icon { anchors.centerIn: parent; width: 13; height: 13; name: "star"; filled: true; color: window.warn }
                            }
                            Rectangle {
                                visible: tile.broken || tile.current
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 7
                                width: badgeLabel.implicitWidth + 14
                                height: 20
                                radius: 10
                                color: tile.current ? window.accent2 : "#e6b91c1c"
                                Label {
                                    id: badgeLabel
                                    anchors.centerIn: parent
                                    text: tile.current ? qsTr("ON") : qsTr("CRASHES")
                                    font.pixelSize: 9
                                    font.weight: Font.Black
                                    font.letterSpacing: 0.8
                                    color: "white"
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: "transparent"
                                border.width: tile.current ? 2 : 1
                                border.color: tile.current ? window.accent2 : tileMouse.containsMouse ? Qt.alpha("white", 0.35) : Qt.alpha("white", 0.06)
                            }
                            scale: tileMouse.pressed ? 0.97 : tileMouse.containsMouse ? 1.015 : 1
                            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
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
                            onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) window.askName(tile.modelData) }
                        }
                    }
                }
                Column {
                    anchors.centerIn: grid
                    width: grid.width - 40
                    spacing: 12
                    visible: window.shownLenses.length === 0
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: window.quiet
                        text: !backend.lensFolderFound ? qsTr("The Lens folder cannot be found:\n%1").arg(backend.lensFolder)
                              : window.query.length > 0 ? qsTr("No Lens matches “%1”.").arg(search.text.trim())
                              : window.shelf === "favorites" ? qsTr("No favorites yet. Right-click a Lens, or ☆ at the top.")
                              : qsTr("No Lenses in this folder.")
                    }
                    Btn {
                        visible: !backend.lensFolderFound
                        anchors.horizontalCenter: parent.horizontalCenter
                        primary: true
                        text: qsTr("Choose the folder…")
                        onClicked: folderDialog.open()
                    }
                }
            }

            // ============ EFFECTS ============
            // The list of effects stays put: the ones on are tuned in the panel docked at the bottom.
            Item {
                id: effectsPage
                anchors.fill: parent
                visible: window.page === "effects"

                Column {
                    id: effectsHead
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 20
                    anchors.topMargin: 22
                    spacing: 6
                    Item {
                        width: parent.width
                        height: 34
                        PageHead {
                            anchors.verticalCenter: parent.verticalCenter
                            title: qsTr("Effects")
                            note: qsTr("%1 / %2 on").arg(backend.effectLayers.length).arg(backend.mostEffects)
                        }
                        Btn {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: 32
                            visible: backend.effectLayers.length > 0
                            text: qsTr("All off")
                            onClicked: backend.clearEffects()
                        }
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        color: window.quiet
                        font.pixelSize: 12
                        text: qsTr("Filters laid over the Lens. Click one to turn it on or off.")
                    }
                }

                Flickable {
                    id: effectList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: effectsHead.bottom
                    anchors.bottom: dock.top
                    anchors.topMargin: 14
                    anchors.bottomMargin: 10
                    clip: true
                    contentHeight: effectGrid.height + 8
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    Grid {
                        id: effectGrid
                        x: 20
                        width: effectList.width - 40
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 8
                        Repeater {
                            model: backend.effects
                            AbstractButton {
                                id: effectButton
                                required property var modelData
                                readonly property bool on: backend.effectLayers.some(layer => layer.id === modelData.id)
                                width: (effectGrid.width - effectGrid.columnSpacing) / 2
                                height: 44
                                hoverEnabled: true
                                focusPolicy: Qt.NoFocus
                                enabled: on || backend.effectLayers.length < backend.mostEffects
                                opacity: enabled ? 1 : 0.35
                                onClicked: backend.toggleEffect(modelData.id)
                                background: Rectangle {
                                    radius: 12
                                    color: effectButton.on ? Qt.alpha(window.accent, 0.16)
                                                           : effectButton.hovered ? window.hover : window.raised
                                    border.width: 1
                                    border.color: effectButton.on ? Qt.alpha(window.accent2, 0.7)
                                                                  : effectButton.hovered ? window.lineStrong : window.line
                                }
                                contentItem: Item {
                                    Label {
                                        anchors.left: parent.left
                                        anchors.right: effectDot.left
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: effectButton.modelData.name
                                        elide: Text.ElideRight
                                        font.pixelSize: 13
                                        font.weight: effectButton.on ? Font.Bold : Font.Medium
                                        color: effectButton.on ? window.ink : window.quiet
                                    }
                                    Rectangle {
                                        id: effectDot
                                        anchors.right: parent.right
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 10
                                        height: 10
                                        radius: 5
                                        color: effectButton.on ? window.accent2 : "transparent"
                                        border.width: effectButton.on ? 0 : 1.5
                                        border.color: window.faint
                                    }
                                }
                            }
                        }
                    }
                }

                // The effects that are on, with where they apply and how strong.
                Rectangle {
                    id: dock
                    anchors.left: parent.left
                    anchors.leftMargin: 1
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: backend.effectLayers.length > 0 ? dockColumn.implicitHeight + 32 : 0
                    visible: height > 0
                    color: window.bg
                    Rectangle { width: parent.width; height: 1; color: window.line }
                    Column {
                        id: dockColumn
                        x: 20
                        y: 16
                        width: parent.width - 40
                        spacing: 10
                        Label {
                            text: qsTr("On now")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 1.3
                            font.capitalization: Font.AllUppercase
                            color: window.quiet
                        }
                        Repeater {
                            model: backend.effectLayers
                            Rectangle {
                                id: layerCard
                                required property var modelData
                                width: dockColumn.width
                                height: 84
                                radius: 12
                                color: window.raised
                                border.width: 1
                                border.color: window.line
                                Label {
                                    x: 14
                                    y: 12
                                    width: parent.width - layerWhere.width - 70
                                    text: layerCard.modelData.name
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: window.ink
                                }
                                Segmented {
                                    id: layerWhere
                                    anchors.right: layerOff.left
                                    anchors.rightMargin: 6
                                    y: 6
                                    implicitHeight: 30
                                    options: window.wheres.map((label, index) => ({ label: label, value: index }))
                                    value: layerCard.modelData.where
                                    onChosen: v => backend.setEffectWhere(layerCard.modelData.id, v)
                                }
                                Btn {
                                    id: layerOff
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    y: 6
                                    implicitHeight: 30
                                    ghost: true
                                    glyph: "close"
                                    onClicked: backend.toggleEffect(layerCard.modelData.id)
                                }
                                Slider {
                                    x: 6
                                    y: 42
                                    width: parent.width - 12
                                    from: 0
                                    to: 1
                                    value: layerCard.modelData.amount
                                    onPressedChanged: if (!pressed) backend.setEffectAmount(layerCard.modelData.id, value)
                                    Accessible.name: qsTr("Strength of %1").arg(layerCard.modelData.name)
                                }
                            }
                        }
                    }
                }
            }

            // ============ SETTINGS ============
            Flickable {
                id: settingsPage
                anchors.fill: parent
                visible: window.page === "settings"
                clip: true
                contentHeight: settingsColumn.height + 48
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: settingsColumn
                    x: 20
                    y: 22
                    width: settingsPage.width - 40
                    spacing: 22
                    PageHead { title: qsTr("Settings"); note: "ANDY Cam " + backend.appVersion }

                    Section {
                        title: qsTr("Camera")
                        icon: "camera"
                        Column {
                            width: parent.width
                            spacing: 6
                            Select {
                                width: parent.width
                                model: backend.sources
                                currentIndex: window.sourceIndex
                                onActivated: index => backend.selectSource(index)
                            }
                            Label {
                                visible: backend.cameraFormat.length > 0 && window.sourceIndex > 0
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: backend.cameraFormat
                                color: window.faint
                                font.pixelSize: 11
                            }
                        }
                        Toggle {
                            text: qsTr("Mirror")
                            detail: qsTr("Flips the picture left to right, in the preview and for OBS.")
                            checked: backend.mirror
                            onToggled: on => backend.mirror = on
                        }
                        Toggle {
                            text: qsTr("Reopen this camera at startup")
                            checked: backend.autoCamera
                            onToggled: on => backend.autoCamera = on
                        }
                    }

                    Section {
                        title: qsTr("Face tracking")
                        icon: "lenses"
                        Toggle {
                            text: qsTr("NVIDIA Maxine")
                            detail: qsTr("Your RTX card follows the face, not the CPU. Uses the NVIDIA AR SDK installed on the PC.")
                            checked: backend.maxineEnabled
                            onToggled: on => backend.maxineEnabled = on
                        }
                        Row {
                            width: parent.width
                            spacing: 8
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8
                                height: 8
                                radius: 4
                                color: backend.maxineReady ? window.good : backend.maxineEnabled ? window.warn : window.faint
                            }
                            Label {
                                width: parent.width - 16
                                wrapMode: Text.Wrap
                                font.pixelSize: 11
                                color: window.quiet
                                text: backend.maxineStatus
                            }
                        }
                        // Only without Maxine: the CPU's face model, downloaded once.
                        Column {
                            visible: !backend.lensResourcesReady
                            width: parent.width
                            spacing: 8
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                color: window.warn
                                font.pixelSize: 12
                                text: qsTr("Without Maxine, face Lenses need the face model (one-time download).")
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
                            Btn {
                                primary: !backend.fetchingResources
                                text: backend.fetchingResources ? qsTr("Stop") : qsTr("Download")
                                onClicked: backend.fetchingResources ? backend.cancelLensResources() : backend.fetchLensResources()
                            }
                        }
                    }

                    Section {
                        title: qsTr("Performance")
                        icon: "settings"
                        Choice {
                            text: qsTr("Working resolution")
                            detail: backend.processingHeight !== backend.activeHeight
                                    ? qsTr("Takes effect at the next start.")
                                    : qsTr("The Cam Link's 1080p is scaled to this as it arrives. 720p is the sweet spot.")
                            options: [{ label: "1080p", value: 1080 }, { label: "720p", value: 720 },
                                      { label: "540p", value: 540 }, { label: "360p", value: 360 }]
                            value: backend.processingHeight
                            onChosen: v => backend.processingHeight = v
                        }
                        Btn {
                            visible: backend.processingHeight !== backend.activeHeight
                            primary: true
                            text: qsTr("Restart ANDY Cam now")
                            onClicked: backend.restartApp()
                        }
                        Choice {
                            text: qsTr("Frames per second")
                            detail: qsTr("Fewer frames, less work. 30 is plenty for a stream.")
                            options: [{ label: qsTr("Camera"), value: 0 }, { label: "30", value: 30 }, { label: "25", value: 25 },
                                      { label: "20", value: 20 }, { label: "15", value: 15 }]
                            value: backend.maxFps
                            onChosen: v => backend.maxFps = v
                        }
                        Toggle {
                            text: qsTr("Preview in the window")
                            detail: qsTr("Off: OBS still gets the picture. The preview also stops when the window is hidden.")
                            checked: backend.previewEnabled
                            onToggled: on => backend.previewEnabled = on
                        }
                    }

                    Section {
                        title: qsTr("Startup")
                        icon: "live"
                        Toggle {
                            text: qsTr("Virtual camera on at launch")
                            detail: qsTr("OBS always finds the “ANDY Cam” camera ready.")
                            checked: backend.autoOutput
                            onToggled: on => backend.autoOutput = on
                        }
                        Toggle {
                            text: qsTr("Start minimized")
                            detail: backend.trayAvailable ? qsTr("Opens straight into the icon next to the clock.")
                                                          : qsTr("Opens minimized in the taskbar.")
                            checked: backend.startMinimized
                            onToggled: on => backend.startMinimized = on
                        }
                        Toggle {
                            visible: backend.trayAvailable
                            text: qsTr("Close button minimizes to the clock")
                            detail: qsTr("The virtual camera keeps going. To quit: right-click the icon → Quit.")
                            checked: backend.closeToTray
                            onToggled: on => backend.closeToTray = on
                        }
                        Toggle {
                            text: qsTr("Start without a Lens")
                            detail: qsTr("Otherwise, the last Lens worn comes back.")
                            checked: backend.startWithoutLens
                            onToggled: on => backend.startWithoutLens = on
                        }
                    }

                    Section {
                        title: qsTr("Lenses")
                        icon: "lenses"
                        Column {
                            width: parent.width
                            spacing: 8
                            Label { text: qsTr("Check all Lenses"); color: window.ink; font.pixelSize: 13; font.weight: Font.Medium }
                            Label {
                                width: parent.width
                                wrapMode: Text.Wrap
                                color: window.quiet
                                font.pixelSize: 11
                                text: qsTr("Sit in front of the camera. Each Lens is tried on its own: the ones that crash get marked, and the ones without a picture get a thumbnail.")
                            }
                            ProgressBar {
                                width: parent.width
                                visible: backend.checkingLenses
                                value: backend.checkProgress
                            }
                            Label {
                                width: parent.width
                                visible: backend.checkStatus.length > 0
                                wrapMode: Text.Wrap
                                color: backend.checkingLenses ? window.quiet : window.good
                                font.pixelSize: 11
                                text: backend.checkStatus
                            }
                            Btn {
                                primary: !backend.checkingLenses
                                glyph: backend.checkingLenses ? "close" : "check"
                                text: backend.checkingLenses ? qsTr("Stop") : qsTr("Start the check")
                                onClicked: backend.checkingLenses ? backend.stopLensCheck() : backend.startLensCheck()
                            }
                        }
                    }

                    Section {
                        title: qsTr("OSC remote")
                        icon: "remote"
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
                            text: qsTr("Accept other devices on the network")
                            detail: qsTr("To control it from a phone or another PC.")
                            checked: backend.oscRemote
                            onToggled: on => checked = on
                        }
                        Btn {
                            primary: true
                            text: qsTr("Apply")
                            onClicked: backend.setOsc(oscPortBox.value, oscRemoteToggle.checked)
                        }
                        Row {
                            width: parent.width
                            spacing: 8
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8
                                height: 8
                                radius: 4
                                color: window.oscOn ? window.good : window.warn
                            }
                            Label {
                                width: parent.width - 16
                                wrapMode: Text.Wrap
                                font.pixelSize: 11
                                color: window.quiet
                                text: backend.oscStatus
                            }
                        }
                    }
                }
            }
        }
    }

    // =====================================================================
    // Menus and dialogs
    // =====================================================================
    Menu {
        id: lensMenu
        property var lens: null
        MenuItem {
            text: lensMenu.lens && lensMenu.lens.path === backend.lensPath ? qsTr("Take off") : qsTr("Wear")
            onTriggered: window.wear(lensMenu.lens)
        }
        MenuItem {
            text: lensMenu.lens && backend.favoriteIds.indexOf(lensMenu.lens.id) >= 0 ? qsTr("Remove from favorites") : qsTr("Add to favorites")
            onTriggered: backend.toggleFavorite(lensMenu.lens.id)
        }
        MenuItem {
            text: qsTr("Rename…")
            onTriggered: window.askName(lensMenu.lens)
        }
        MenuItem {
            visible: lensMenu.lens !== null && backend.brokenIds.indexOf(lensMenu.lens.id) >= 0
            height: visible ? implicitHeight : 0
            text: qsTr("Unmark “crashes”")
            onTriggered: backend.forgetBroken(lensMenu.lens.id)
        }
        MenuItem {
            visible: lensMenu.lens !== null && lensMenu.lens.imported === true
            height: visible ? implicitHeight : 0
            text: qsTr("Remove this imported Lens")
            onTriggered: backend.removeImportedLens(lensMenu.lens.id)
        }
        MenuItem {
            text: qsTr("Retake the thumbnail")
            enabled: lensMenu.lens !== null && lensMenu.lens.path === backend.lensPath
            onTriggered: backend.takeThumbnail()
        }
    }
    Dialog {
        id: renameDialog
        property var lens: null
        anchors.centerIn: parent
        modal: true
        title: qsTr("Rename Lens #%1").arg(lens ? lens.id : "")
        standardButtons: Dialog.Ok | Dialog.Cancel
        onOpened: renameField.forceActiveFocus()
        onAccepted: backend.renameLens(lens.id, renameField.text)
        TextField {
            id: renameField
            width: 360
            placeholderText: qsTr("Name (empty = original name)")
            selectByMouse: true
            onAccepted: renameDialog.accept()
        }
    }
    FolderDialog {
        id: folderDialog
        title: qsTr("Snap Camera's cache\\lenses folder")
        onAccepted: backend.setLensFolder(selectedFolder)
    }
    FileDialog {
        id: importDialog
        title: qsTr("Import Lenses")
        fileMode: FileDialog.OpenFiles
        nameFilters: [qsTr("Snap Lenses (*.lns)"), qsTr("All files (*)")]
        onAccepted: backend.importLenses(selectedFiles)
    }
    // Lens files dropped anywhere on the window are imported.
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onEntered: drag => drag.accept(Qt.CopyAction)
        onDropped: drop => {
            if (drop.hasUrls) {
                backend.importLenses(drop.urls)
                window.page = "lenses"
            }
        }
        Rectangle {
            anchors.fill: parent
            visible: parent.containsDrag
            color: Qt.alpha(window.accent, 0.18)
            border.width: 3
            border.color: window.accent2
            Label {
                anchors.centerIn: parent
                text: qsTr("Drop to import the Lenses")
                font.pixelSize: 24
                font.weight: Font.Bold
                color: "white"
            }
        }
    }
    FileDialog {
        id: photoDialog
        title: qsTr("Choose a photo for this Lens")
        nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.webp *.bmp)")]
        onAccepted: backend.chooseLensPhoto(selectedFile)
    }

    Shortcut { sequences: [StandardKey.Quit]; onActivated: { window.quitting = true; Qt.quit() } }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { window.page = "lenses"; search.forceActiveFocus() } }
    Connections {
        target: backend
        function onPhotoRequested() { photoDialog.open() }
    }
    Component.onCompleted: {
        backend.attach(preview.videoSink)
        if (startWithPattern)
            backend.selectSource(0, false)
        else
            backend.startCamera()
        backend.restoreLastLens()
        if (startTab !== "")
            window.page = startTab
    }
}
