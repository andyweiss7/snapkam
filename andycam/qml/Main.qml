import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia

// ANDY Cam: a narrow bar of pages on the left, the picture in the middle with the virtual
// camera below it, and the page on the right: Filter or Settings.
ApplicationWindow {
    id: window
    visible: false // shown by main.cpp, unless ANDY Cam starts minimized
    width: 1360
    height: 800
    minimumWidth: 1000
    minimumHeight: 600
    title: "ANDY Cam"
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
        girl: "M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z",
        test: "M3 7V5a2 2 0 0 1 2-2h2 M17 3h2a2 2 0 0 1 2 2v2 M21 17v2a2 2 0 0 1-2 2h-2 M7 21H5a2 2 0 0 1-2-2v-2 M8 14s1.5 2 4 2 4-2 4-2 M9 9h.01 M15 9h.01",
        none: "M12 2a10 10 0 1 0 0 20a10 10 0 1 0 0-20z M4.93 4.93l14.14 14.14",
        settings: "M21 4h-7 M10 4H3 M21 12h-9 M8 12H3 M21 20h-5 M12 20H3 M14 2v4 M8 10v4 M16 18v4",
        chip: "M6 4h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z M9 9h6v6H9z M15 2v2 M15 20v2 M2 15h2 M2 9h2 M20 15h2 M20 9h2 M9 2v2 M9 20v2",
        close: "M18 6L6 18 M6 6l12 12",
        camera: "M23 7l-7 5 7 5V7z M3 5h11a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z",
        live: "M4.9 19.1C1 15.2 1 8.8 4.9 4.9 M7.8 16.2c-2.3-2.3-2.3-6.1 0-8.5 M12 10a2 2 0 1 0 0 4a2 2 0 1 0 0-4z M16.2 7.8c2.3 2.3 2.3 6.1 0 8.5 M19.1 4.9C23 8.8 23 15.1 19.1 19",
        chevron: "M6 9l6 6 6-6",
        check: "M20 6L9 17l-5-5",
        flip: "M8 3H5a2 2 0 0 0-2 2v14c0 1.1.9 2 2 2h3 M16 3h3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-3 M12 20v2 M12 14v2 M12 8v2 M12 2v2",
        remote: "M5 12.55a11 11 0 0 1 14.08 0 M1.42 9a16 16 0 0 1 21.16 0 M8.53 16.11a6 6 0 0 1 6.95 0 M12 20h.01"
    })

    // ---- State ----
    property string page: startPage === "settings" ? "settings" : "filter"
    property bool quitting: false  // set by the tray's "Quit": the cross then closes for real
    property bool hasTray: false   // set by main.cpp
    readonly property var filters: [
        { id: "girl", name: qsTr("Girl"), glyph: "girl", detail: qsTr("Softer face, smooth skin, makeup") },
        { id: "test", name: qsTr("TEST"), glyph: "test", detail: qsTr("Shows the 106 face points and where each step runs") },
        { id: "none", name: qsTr("No filter"), glyph: "none", detail: qsTr("The camera as it is") }
    ]
    readonly property var currentFilter: filters.find(f => f.id === backend.filter) || filters[0]

    Component.onCompleted: backend.preview = preview.videoSink
    onVisibilityChanged: backend.previewShown = window.visibility !== Window.Minimized && window.visibility !== Window.Hidden
    onClosing: close => {
        if (window.hasTray && backend.closeToTray && !window.quitting) {
            close.accepted = false
            window.hide()
        }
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


    // A slider with its name and value, applied while it moves.
    component LookSlider: Column {
        id: look
        property alias text: lookName.text
        property real value: 0
        signal moved(real value)
        width: parent ? parent.width : 300
        spacing: 2
        Item {
            width: parent.width
            height: 18
            Label { id: lookName; anchors.verticalCenter: parent.verticalCenter; color: window.ink; font.pixelSize: 13; font.weight: Font.Medium }
            Label {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(lookSlider.value * 100) + " %"
                color: window.quiet
                font.pixelSize: 12
                font.features: { "tnum": 1 }
            }
        }
        Slider {
            id: lookSlider
            width: parent.width
            leftPadding: 0
            rightPadding: 0
            from: 0
            to: 1
            value: look.value
            live: true
            onMoved: look.moved(value)
        }
    }

    // A filter to pick, as a card.
    component FilterCard: AbstractButton {
        id: card
        required property var filter
        readonly property bool selected: backend.filter === filter.id
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        implicitHeight: 64
        onClicked: backend.filter = filter.id
        background: Rectangle {
            radius: 14
            color: card.selected ? Qt.alpha(window.accent, 0.13) : card.hovered ? window.hover : window.raised
            border.width: 1
            border.color: card.selected ? Qt.alpha(window.accent, 0.7) : window.line
        }
        contentItem: Item {
            Rectangle {
                id: cardBadge
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                height: 40
                radius: 12
                color: window.field
                gradient: card.selected ? badgeGradient : null
                Gradient {
                    id: badgeGradient
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: window.accent }
                    GradientStop { position: 1; color: window.accent2 }
                }
                Icon { anchors.centerIn: parent; width: 20; height: 20; name: card.filter.glyph; color: card.selected ? "white" : window.quiet }
            }
            Column {
                anchors.left: cardBadge.right
                anchors.leftMargin: 14
                anchors.right: cardCheck.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Label { text: card.filter.name; font.pixelSize: 14; font.weight: Font.Bold; color: window.ink }
                Label { width: parent.width; text: card.filter.detail; font.pixelSize: 11; color: window.quiet; elide: Text.ElideRight }
            }
            Icon {
                id: cardCheck
                visible: card.selected
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                name: "check"
                color: window.accent2
            }
        }
    }

    // A line of the face tracking check: a name, a value, a colour.
    component StatRow: Item {
        property alias label: statLabel.text
        property alias value: statValue.text
        property color tone: window.ink
        width: parent ? parent.width : 300
        height: 20
        Label { id: statLabel; anchors.verticalCenter: parent.verticalCenter; color: window.quiet; font.pixelSize: 12 }
        Label {
            id: statValue
            anchors.right: parent.right
            anchors.left: statLabel.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
            color: parent.tone
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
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
                NavButton { text: qsTr("Filter"); glyph: "girl"; selected: window.page === "filter"; onClicked: window.page = "filter" }
                NavButton { text: qsTr("Settings"); glyph: "settings"; selected: window.page === "settings"; onClicked: window.page = "settings" }
            }
            // At the bottom: the graphics card, OSC, and whether OBS is getting the picture.
            Column {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 20
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 16
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 20
                    height: 20
                    Icon { anchors.fill: parent; name: "chip"; color: backend.onGpu ? window.good : window.onAir }
                    HoverHandler { id: gpuHover }
                    ToolTip.visible: gpuHover.hovered
                    ToolTip.text: qsTr("Face tracking: %1").arg(backend.device)
                }
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 20
                    height: 20
                    Icon { anchors.fill: parent; name: "remote"; color: backend.oscStatus.startsWith("Listening") ? window.good : window.faint }
                    HoverHandler { id: oscHover }
                    ToolTip.visible: oscHover.hovered
                    ToolTip.text: "OSC · " + backend.oscStatus
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 10
                    height: 10
                    radius: 5
                    color: backend.virtualOn ? window.onAir : window.faint
                    HoverHandler { id: camHover }
                    ToolTip.visible: camHover.hovered
                    ToolTip.text: backend.virtualOn ? qsTr("Virtual camera on") : qsTr("Virtual camera off")
                }
            }
        }

        // ---- The picture ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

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
                        text: window.currentFilter.name
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        color: backend.filter === "none" ? window.faint : window.ink
                        elide: Text.ElideRight
                    }
                    Label {
                        width: parent.width
                        text: [backend.cameraText,
                               backend.filter === "none" ? "" : backend.faceFound ? qsTr("Face found") : qsTr("No face"),
                               backend.fps > 0 ? Math.round(backend.fps) + " fps" : ""].filter(t => t.length > 0).join("   ·   ")
                        font.pixelSize: 12
                        color: window.quiet
                        elide: Text.ElideRight
                    }
                }
                Btn {
                    glyph: "flip"
                    active: backend.mirror
                    glyphColor: backend.mirror ? window.warn : window.ink
                    ToolTip.visible: hovered
                    ToolTip.delay: 400
                    ToolTip.text: backend.mirror ? qsTr("Mirrored · click to show it as others see it") : qsTr("Not mirrored · click to mirror")
                    onClicked: backend.mirror = !backend.mirror
                }
            }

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
                border.color: backend.virtualOn ? Qt.alpha(window.onAir, 0.45) : window.line
                clip: true

                VideoOutput {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 1
                    fillMode: VideoOutput.PreserveAspectFit
                }
                Column {
                    anchors.centerIn: parent
                    visible: backend.cameraError.length > 0 || backend.trackerError.length > 0
                    spacing: 10
                    width: Math.min(parent.width - 60, 460)
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 30; height: 30; name: "camera"; color: window.faint }
                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: window.quiet
                        font.pixelSize: 13
                        text: [backend.cameraError,
                               backend.trackerError.length > 0 ? qsTr("Face tracking could not start: %1").arg(backend.trackerError) : ""]
                              .filter(t => t.length > 0).join("\n\n")
                    }
                }
                Rectangle {
                    visible: backend.virtualOn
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
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: "white" }
                        Label { text: qsTr("LIVE · OBS"); font.pixelSize: 10; font.weight: Font.Black; font.letterSpacing: 1.4; color: "white" }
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
                    onClicked: backend.toggleVirtual()
                    ToolTip.visible: hovered
                    ToolTip.delay: 500
                    ToolTip.text: backend.virtualOn ? qsTr("OBS is getting the “ANDY Cam” camera. Click to stop.")
                                                    : qsTr("Send the picture to the “ANDY Cam” camera (for OBS)")
                    background: Rectangle {
                        radius: 14
                        color: backend.virtualOn ? (onAirButton.hovered ? "#b91c1c" : "#dc2626")
                                                 : (onAirButton.hovered ? window.hover : window.raised)
                        border.width: backend.virtualOn ? 0 : 1
                        border.color: window.lineStrong
                    }
                    contentItem: Item {
                        Row {
                            id: onAirRow
                            anchors.centerIn: parent
                            spacing: 12
                            Icon { anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; name: "live"; color: backend.virtualOn ? "white" : window.quiet }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Label {
                                    text: qsTr("Virtual camera")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.8
                                    font.capitalization: Font.AllUppercase
                                    color: backend.virtualOn ? "#fecaca" : window.faint
                                }
                                Label {
                                    text: backend.virtualOn ? qsTr("On air · %1p").arg(backend.outputHeight) : qsTr("Off · click to start")
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: "white"
                                }
                            }
                        }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    visible: !backend.virtualOn && backend.virtualError.length > 0
                    text: backend.virtualError
                    color: window.warn
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Item { Layout.fillWidth: true; visible: backend.virtualOn || backend.virtualError.length === 0 }
                Icon { Layout.preferredWidth: 18; Layout.preferredHeight: 18; name: "camera"; color: window.quiet }
                Select {
                    Layout.preferredWidth: 280
                    model: backend.cameras
                    currentIndex: backend.cameraIndex
                    displayText: currentIndex >= 0 ? currentText : qsTr("No camera")
                    onActivated: index => backend.cameraIndex = index
                    Accessible.name: qsTr("Camera")
                }
            }
        }

        // ---- The page ----
        Rectangle {
            Layout.preferredWidth: Math.round(Math.min(460, Math.max(360, window.width * 0.3)))
            Layout.fillHeight: true
            color: window.panel
            Rectangle { anchors.left: parent.left; width: 1; height: parent.height; color: window.line }

            // ============ FILTER ============
            Flickable {
                id: filterPage
                anchors.fill: parent
                visible: window.page === "filter"
                clip: true
                contentHeight: filterColumn.height + 48
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: filterColumn
                    x: 20
                    y: 22
                    width: filterPage.width - 40
                    spacing: 22
                    PageHead { title: qsTr("Filter") }

                    Column {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: window.filters
                            FilterCard { required property var modelData; filter: modelData; width: parent.width }
                        }
                    }

                    Section {
                        visible: backend.filter !== "none"
                        title: qsTr("Girl look")
                        icon: "girl"
                        LookSlider { text: qsTr("Face shape"); value: backend.shape; onMoved: v => backend.shape = v }
                        LookSlider { text: qsTr("Skin"); value: backend.skin; onMoved: v => backend.skin = v }
                        LookSlider { text: qsTr("Makeup"); value: backend.makeup; onMoved: v => backend.makeup = v }
                        Column {
                            width: parent.width
                            spacing: 10
                            Label { text: qsTr("Lipstick"); color: window.ink; font.pixelSize: 13; font.weight: Font.Medium }
                            Row {
                                spacing: 10
                                Repeater {
                                    model: backend.lipsticks
                                    Column {
                                        id: swatch
                                        required property int index
                                        required property string modelData
                                        readonly property bool chosen: backend.lipstick === index
                                        spacing: 5
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: 34
                                            height: 34
                                            radius: 17
                                            color: backend.lipstickColors[swatch.index]
                                            border.width: swatch.chosen ? 3 : 1
                                            border.color: swatch.chosen ? "white" : window.lineStrong
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.lipstick = swatch.index
                                            }
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: swatch.modelData
                                            font.pixelSize: 10
                                            color: swatch.chosen ? window.ink : window.faint
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        title: qsTr("Face tracking check")
                        icon: "chip"
                        Rectangle {
                            width: parent.width
                            height: gpuLine.implicitHeight + 20
                            radius: 10
                            color: Qt.alpha(backend.onGpu ? window.good : window.onAir, 0.1)
                            border.width: 1
                            border.color: Qt.alpha(backend.onGpu ? window.good : window.onAir, 0.4)
                            Label {
                                id: gpuLine
                                x: 12
                                width: parent.width - 24
                                anchors.verticalCenter: parent.verticalCenter
                                wrapMode: Text.Wrap
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: backend.onGpu ? window.good : window.onAir
                                text: backend.trackerError.length > 0 ? qsTr("Face tracking is not running: %1").arg(backend.trackerError)
                                      : backend.device === "loading" ? qsTr("Starting face tracking…")
                                      : backend.onGpu ? qsTr("Face tracking runs on %1").arg(backend.device)
                                      : qsTr("Face tracking runs on %1, not the graphics card: %2").arg(backend.device).arg(backend.gpuProblem)
                            }
                        }
                        Column {
                            width: parent.width
                            spacing: 4
                            StatRow { label: qsTr("Face"); value: backend.faceFound ? qsTr("found") : qsTr("none"); tone: backend.faceFound ? window.good : window.quiet }
                            StatRow { label: qsTr("Face tracking"); value: backend.trackMs.toFixed(1) + " ms" }
                            StatRow { label: qsTr("Girl drawing (processor)"); value: backend.filterMs.toFixed(1) + " ms" }
                            StatRow { label: qsTr("Frames"); value: backend.fps.toFixed(1) + " fps"; tone: backend.fps >= 28 || backend.fps === 0 ? window.ink : window.warn }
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
                    PageHead { title: qsTr("Settings") }

                    Section {
                        title: qsTr("Camera")
                        icon: "camera"
                        Column {
                            width: parent.width
                            spacing: 6
                            Select {
                                width: parent.width
                                model: backend.cameras
                                currentIndex: backend.cameraIndex
                                displayText: currentIndex >= 0 ? currentText : qsTr("No camera")
                                onActivated: index => backend.cameraIndex = index
                            }
                            Label {
                                width: parent.width
                                text: backend.cameraText.length > 0 ? qsTr("%1 · remembered for next time").arg(backend.cameraText) : ""
                                visible: text.length > 0
                                color: window.quiet
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }
                        }
                        Toggle {
                            text: qsTr("Mirror")
                            detail: qsTr("Like a mirror, as streamers usually show themselves.")
                            checked: backend.mirror
                            onToggled: on => backend.mirror = on
                        }
                    }

                    Section {
                        title: qsTr("Virtual camera")
                        icon: "live"
                        Choice {
                            text: qsTr("Size")
                            detail: qsTr("What OBS gets from the “ANDY Cam” camera. 720p costs less.")
                            options: [{ label: "1080p", value: 1080 }, { label: "720p", value: 720 }]
                            value: backend.outputHeight
                            onChosen: v => backend.outputHeight = v
                        }
                        Label {
                            width: parent.width
                            text: backend.virtualOn ? qsTr("On: OBS can use the “ANDY Cam” video capture device.")
                                  : backend.virtualError.length > 0 ? backend.virtualError : qsTr("Off.")
                            color: backend.virtualOn ? window.good : backend.virtualError.length > 0 ? window.warn : window.quiet
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }

                    Section {
                        title: qsTr("Window")
                        icon: "settings"
                        Toggle {
                            text: qsTr("Start minimized")
                            detail: qsTr("Open in the tray by the clock, with the virtual camera on.")
                            checked: backend.startMinimized
                            onToggled: on => backend.startMinimized = on
                        }
                        Toggle {
                            visible: backend.trayAvailable
                            text: qsTr("Close to the tray")
                            detail: qsTr("The cross hides the window; OBS keeps getting the picture. Quit from the tray icon.")
                            checked: backend.closeToTray
                            onToggled: on => backend.closeToTray = on
                        }
                    }

                    Section {
                        title: qsTr("OSC remote")
                        icon: "remote"
                        Item {
                            width: parent.width
                            height: 40
                            Label { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Port"); color: window.ink; font.pixelSize: 13; font.weight: Font.Medium }
                            TextField {
                                id: portField
                                anchors.right: parent.right
                                width: 110
                                height: 40
                                text: String(backend.oscPort)
                                horizontalAlignment: Text.AlignHCenter
                                validator: IntValidator { bottom: 1; top: 65535 }
                                color: window.ink
                                background: Rectangle {
                                    radius: 10
                                    color: window.field
                                    border.width: 1
                                    border.color: portField.activeFocus ? window.accent : window.line
                                }
                                onEditingFinished: backend.oscPort = parseInt(text)
                            }
                        }
                        Label {
                            width: parent.width
                            text: backend.oscStatus
                            color: backend.oscStatus.startsWith("Listening") ? window.good : window.warn
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                        Label {
                            width: parent.width
                            textFormat: Text.PlainText
                            text: "/andycam/filter  girl | test | none\n/andycam/shape  0 … 1\n/andycam/skin  0 … 1\n/andycam/makeup  0 … 1\n/andycam/lipstick  0 … 4\n/andycam/mirror  0 | 1\n/andycam/virtual  0 | 1"
                            color: window.quiet
                            font.family: "monospace"
                            font.pixelSize: 11
                            lineHeight: 1.3
                        }
                    }

                    Label {
                        width: parent.width
                        text: qsTr("Face models: InsightFace buffalo_s (non-commercial use). Font: Bricolage Grotesque (OFL).")
                        color: window.faint
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
