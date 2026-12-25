pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Yasb
import Yasb.Bar
import Yasb.Themes
import "../FrameWelcome"

// The app bar under the workspaces: the favourite apps (AppList.qml), then the other open apps of this
// screen, on every workspace, one icon per app, loose on the bar. A dot toward the screen's edge marks an app with
// windows, and a longer one in the accent colour the app in front. Resting the pointer on an icon shows its windows,
// live, in the bar's shared panel (Popout.qml, via `popoutParts` in frame.qml); click one there to switch to it. Click
// an icon to switch to its window (again to minimize it), or to start a favourite; middle-click starts another one;
// drag a favourite to move it; right-click shows the app's details (AppInfo.qml) and its pin, icon and divider
// buttons in the panel instead.
Item {
    id: taskbar

    // The icons come once the bars are up: an icon from YASB's providers made while YASB is still creating the bars can
    // lock it up for good (its image thread waits on Python while the bars wait on the image thread)
    property bool iconsReady: false
    Timer {
        running: true
        interval: 1500
        onTriggered: taskbar.iconsReady = true
    }

    required property BarBase bar
    readonly property Theme theme: bar.theme

    property bool on: true
    property int iconSize: 16
    // Room for each icon, and between them, in pixels; a divider's room along the bar
    property int itemSize: 26
    property int spacing: 8
    property int dividerSize: 6
    // Width of the window previews in the panel; their height follows each window's shape
    property int previewWidth: 280
    property int previewMaxHeight: 180
    // At most this many windows of one app in the panel
    property int maxPreviews: 4
    property list<string> ignoreProcesses: []
    property color activeColor: theme.colors.accent
    property color dotColor: theme.colors.textSecondary
    property color hoverColor: Qt.alpha(theme.colors.text, 0.1)
    property color textColor: theme.colors.text
    property color secondaryColor: theme.colors.textSecondary
    property font popupFont
    popupFont.family: theme.popup.font.family
    popupFont.pixelSize: 12
    property font iconFont
    iconFont.family: theme.popup.iconFont.family
    iconFont.pixelSize: 16
    property int animationDuration: 320

    readonly property bool vertical: bar?.vertical ?? true
    readonly property bool shown: on && apps.items.length > 0
    // Each icon has its own panel
    readonly property var popoutParts: {
        const parts = []
        for (let i = 0; i < list.children.length; i++) {
            if (list.children[i].popout)
                parts.push(list.children[i])
        }
        return parts
    }
    // The favourite being dragged, the place among the others it would drop at, and how far the others step aside
    property string dragKey: ""
    property int dragPlace: 0
    property real dragShift: 0
    property bool reordering: false

    implicitWidth: !shown ? 0 : list.implicitWidth
    implicitHeight: !shown ? 0 : list.implicitHeight
    visible: shown

    AppList {
        id: apps

        screenName: taskbar.bar?.screenName ?? ""
        ignoreProcesses: taskbar.ignoreProcesses
    }

    FileDialog {
        id: iconPicker

        property string appId

        title: qsTr("An icon for the favourite")
        nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.svg *.ico *.webp *.bmp)")]
        onAccepted: apps.setIcon(appId, selectedFile.toString())
    }

    // A round glyph button for the panel
    component Action: Rectangle {
        id: action

        property string glyph
        property string label
        signal tapped

        implicitWidth: 30
        implicitHeight: 30
        radius: 15
        color: Qt.alpha(taskbar.textColor, actionHover.hovered ? 0.18 : 0.08)
        Accessible.role: Accessible.Button
        Accessible.name: label
        ToolTip.visible: actionHover.hovered
        ToolTip.text: label
        ToolTip.delay: 500

        Text {
            anchors.centerIn: parent
            text: action.glyph
            color: actionHover.hovered ? taskbar.textColor : taskbar.secondaryColor
            font.family: taskbar.iconFont.family
            font.pixelSize: taskbar.iconFont.pixelSize
        }
        HoverHandler {
            id: actionHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: action.tapped()
        }
    }

    Flow {
        id: list

        anchors.centerIn: parent
        flow: taskbar.vertical ? Flow.TopToBottom : Flow.LeftToRight
        spacing: taskbar.spacing

        Repeater {
            id: repeater

            model: taskbar.shown && taskbar.iconsReady ? apps.items : []

            delegate: AbstractButton {
                id: button

                required property var modelData
                required property int index
                readonly property var windows: modelData.windows
                readonly property bool active: windows.some(window => window.active)
                readonly property bool flashing: windows.some(window => window.flashing)
                readonly property string name: modelData.name
                readonly property bool divider: modelData.divider
                readonly property bool favorite: modelData.favorite !== null
                // The Start app an open app is, to pin it as a favourite
                readonly property string startId: modelData.app?.id ?? ""
                // Steps aside by the dragged one's room when it would drop on its other side
                readonly property real shift: {
                    if (taskbar.dragKey === "" || taskbar.dragKey === modelData.key || !favorite)
                        return 0
                    const from = apps.items.findIndex(item => item.key === taskbar.dragKey)
                    const others = index < from ? index : index - 1
                    const to = others < taskbar.dragPlace ? others : others + 1
                    return to > index ? taskbar.dragShift : to < index ? -taskbar.dragShift : 0
                }

                // A right-click turns the panel to the app's details
                property bool info: false
                property Component popout: divider ? null : panel
                property Component panel: Component {
                    ColumnLayout {
                        // The button can go first, when its app closed
                        Component.onDestruction: if (button) button.info = false

                        // Pin, icon and divider buttons, then the app's details; loaded only on a right-click, as
                        // they ask Windows for the app's processes
                        Row {
                            visible: button.info
                            spacing: 6

                            Action {
                                visible: button.favorite
                                glyph: "image"
                                label: qsTr("Change the icon")
                                onTapped: {
                                    iconPicker.appId = button.modelData.key
                                    iconPicker.open()
                                }
                            }
                            Action {
                                visible: (button.modelData.favorite?.icon ?? "") !== ""
                                glyph: "restart_alt"
                                label: qsTr("Use the app's icon")
                                onTapped: apps.setIcon(button.modelData.key, "")
                            }
                            Action {
                                visible: button.favorite
                                glyph: "more_horiz"
                                label: qsTr("Add a divider after it")
                                onTapped: apps.addDivider(button.modelData.key)
                            }
                            // Favourites are Start's apps; an open app that isn't one pins to YASB's own list
                            Action {
                                visible: button.favorite || button.startId !== "" || button.modelData.task?.pinned === true
                                    || !(button.modelData.task?.id ?? "window:").startsWith("window:")
                                glyph: button.favorite || button.modelData.task?.pinned ? "keep_off" : "keep"
                                label: button.favorite || button.modelData.task?.pinned ? qsTr("Unpin") : qsTr("Pin")
                                onTapped: {
                                    const task = button.modelData.task
                                    if (button.favorite)
                                        apps.unpin(button.modelData.key)
                                    else if (task?.pinned)
                                        apps.tasks.unpin(task.id)
                                    else if (button.startId !== "")
                                        apps.pin(button.startId)
                                    else
                                        apps.tasks.pin(task.id)
                                }
                            }
                        }
                        Loader {
                            active: button.info && button.modelData.task !== null
                            visible: active
                            sourceComponent: AppInfo {
                                service: apps.tasks
                                app: button.modelData.task
                                panelWidth: taskbar.previewWidth
                                textColor: taskbar.textColor
                                secondaryColor: taskbar.secondaryColor
                                fontFamily: taskbar.popupFont.family
                                iconFamily: taskbar.iconFont.family
                            }
                        }

                        ColumnLayout {
                            visible: !button.info || button.modelData.task === null
                            spacing: 10

                            // Only for an app without windows; each window has its own title below
                            RowLayout {
                                visible: button.windows.length === 0
                                spacing: 10

                                Image {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    // The button can go first, when the app closes
                                    source: button?.modelData?.icon ?? ""
                                    sourceSize: Qt.size(24, 24)
                                    smooth: true
                                }
                                Text {
                                    Layout.maximumWidth: taskbar.previewWidth - 34
                                    text: button.name
                                    elide: Text.ElideRight
                                    color: taskbar.textColor
                                    font.family: taskbar.popupFont.family
                                    font.pixelSize: 14
                                    font.weight: 600
                                }
                            }

                            Text {
                                visible: button.windows.length === 0
                                text: button.favorite ? qsTr("Favourite · click to start") : qsTr("Pinned · click to start")
                                color: taskbar.secondaryColor
                                font: taskbar.popupFont
                            }

                            Repeater {
                                model: button.windows.slice(0, taskbar.maxPreviews)

                                delegate: ColumnLayout {
                                    id: entry

                                    required property var modelData

                                    spacing: 6

                                    RowLayout {
                                        Layout.preferredWidth: taskbar.previewWidth
                                        spacing: 8

                                        Image {
                                            Layout.preferredWidth: 16
                                            Layout.preferredHeight: 16
                                            source: apps.iconUrl(entry.modelData.icon) || button.modelData.icon
                                            sourceSize: Qt.size(16, 16)
                                            smooth: true
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: entry.modelData.title
                                            elide: Text.ElideRight
                                            color: entry.modelData.active ? taskbar.textColor : taskbar.secondaryColor
                                            font.family: taskbar.popupFont.family
                                            font.pixelSize: 12
                                            font.weight: entry.modelData.active ? 600 : 400
                                        }
                                        // Closes the window, as its own close button does
                                        Rectangle {
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            radius: 11
                                            color: Qt.alpha(taskbar.textColor, closeHover.hovered ? 0.18 : 0.08)
                                            Accessible.role: Accessible.Button
                                            Accessible.name: qsTr("Close %1").arg(entry.modelData.title)

                                            Text {
                                                anchors.centerIn: parent
                                                text: "close"
                                                color: closeHover.hovered ? taskbar.textColor : taskbar.secondaryColor
                                                font.family: taskbar.iconFont.family
                                                font.pixelSize: taskbar.iconFont.pixelSize
                                            }
                                            HoverHandler {
                                                id: closeHover
                                                cursorShape: Qt.PointingHandCursor
                                            }
                                            TapHandler {
                                                onTapped: apps.tasks.close(entry.modelData.hwnd)
                                            }
                                        }
                                    }
                                    WindowThumbnail {
                                        readonly property real aspect: sourceWidth > 0 && sourceHeight > 0 ? sourceWidth / sourceHeight : 16 / 9

                                        Layout.preferredWidth: Math.min(taskbar.previewWidth, taskbar.previewMaxHeight * aspect)
                                        Layout.preferredHeight: Layout.preferredWidth / aspect
                                        Layout.alignment: Qt.AlignHCenter
                                        // A minimized window has nothing to show
                                        hwnd: entry.modelData.minimized ? 0 : entry.modelData.hwnd
                                        visible: !entry.modelData.minimized

                                        HoverHandler {
                                            cursorShape: Qt.PointingHandCursor
                                        }
                                        TapHandler {
                                            onTapped: apps.tasks.focus(entry.modelData.hwnd)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                implicitWidth: divider && !taskbar.vertical ? taskbar.dividerSize : taskbar.itemSize
                implicitHeight: divider && taskbar.vertical ? taskbar.dividerSize : taskbar.itemSize
                hoverEnabled: !divider
                z: drag.active ? 1 : 0
                Accessible.name: divider ? qsTr("Divider") : name
                transform: Translate {
                    x: taskbar.vertical ? 0 : drag.active ? drag.activeTranslation.x : button.shift
                    y: !taskbar.vertical ? 0 : drag.active ? drag.activeTranslation.y : button.shift

                    Behavior on x {
                        enabled: taskbar.reordering && !drag.active
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }
                    Behavior on y {
                        enabled: taskbar.reordering && !drag.active
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }
                }
                // Handlers rather than onClicked, which a right-click also sends
                TapHandler {
                    id: leftTap

                    enabled: !button.divider
                    acceptedButtons: Qt.LeftButton
                    onTapped: apps.activate(button.modelData)
                }
                TapHandler {
                    enabled: !button.divider
                    acceptedButtons: Qt.MiddleButton
                    onTapped: apps.launch(button.modelData)
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: {
                        if (button.divider)
                            apps.unpin(button.modelData.key)
                        else
                            button.info = !button.info
                    }
                }
                HoverHandler {
                    cursorShape: button.divider ? Qt.ArrowCursor : Qt.PointingHandCursor
                }
                // A favourite drops among the others by where its middle lands
                DragHandler {
                    id: drag

                    enabled: button.favorite
                    target: null
                    xAxis.enabled: !taskbar.vertical
                    yAxis.enabled: taskbar.vertical
                    onActiveChanged: {
                        if (active) {
                            button.info = false
                            taskbar.dragShift = (taskbar.vertical ? button.height : button.width) + list.spacing
                            taskbar.dragPlace = apps.favorites.findIndex(f => f.id === button.modelData.key)
                            taskbar.dragKey = button.modelData.key
                            taskbar.reordering = true
                            return
                        }
                        const place = taskbar.dragPlace
                        // Off first, so the others don't slide back before the new order lays them out
                        taskbar.reordering = false
                        taskbar.dragKey = ""
                        if (place !== button.index)
                            apps.place(button.modelData.key, place)
                    }
                    // Others' places without their step aside, so the drop doesn't chase them
                    onActiveTranslationChanged: {
                        if (!active)
                            return
                        const along = item => taskbar.vertical ? item.y + item.height / 2 : item.x + item.width / 2
                        const middle = along(button) + (taskbar.vertical ? activeTranslation.y : activeTranslation.x)
                        let place = 0
                        for (let i = 0; i < repeater.count; i++) {
                            const other = repeater.itemAt(i)
                            if (other && other !== button && other.favorite && along(other) < middle)
                                place++
                        }
                        taskbar.dragPlace = place
                    }
                }

                background: Rectangle {
                    radius: 8
                    color: button.divider ? "transparent" : button.flashing ? Qt.alpha(taskbar.activeColor, 0.35)
                        : button.hovered ? taskbar.hoverColor : "transparent"
                    scale: leftTap.pressed ? 0.85 : 1

                    Behavior on color {
                        enabled: taskbar.animationDuration > 0
                        ColorAnimation { duration: taskbar.animationDuration * 0.6; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] }
                    }
                }

                contentItem: Item {
                    // A divider: a short line across the bar
                    Rectangle {
                        visible: button.divider
                        anchors.centerIn: parent
                        width: taskbar.vertical ? taskbar.iconSize * 0.75 : 2
                        height: taskbar.vertical ? 2 : taskbar.iconSize * 0.75
                        radius: 1
                        color: taskbar.textColor
                        opacity: 0.3
                    }

                    // A chosen picture, or the app's own icon when there is none or it can't be read
                    Image {
                        visible: !button.divider
                        anchors.centerIn: parent
                        width: taskbar.iconSize
                        height: taskbar.iconSize
                        sourceSize: Qt.size(taskbar.iconSize * 2, taskbar.iconSize * 2)
                        fillMode: Image.PreserveAspectFit
                        source: button.modelData.icon
                        smooth: true
                        asynchronous: true
                        scale: leftTap.pressed ? 0.85 : 1
                        onStatusChanged: {
                            if (status === Image.Error && button.modelData.app)
                                source = apps.appIcon(button.modelData.app)
                        }

                        Behavior on scale {
                            NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] }
                        }
                    }

                    // Toward the screen's edge: left of the icon on a left bar, above it on a top one
                    Rectangle {
                        readonly property string edge: taskbar.bar?.edge ?? "left"
                        readonly property int length: button.active ? 12 : 4

                        visible: !button.divider
                        width: taskbar.vertical ? 4 : length
                        height: taskbar.vertical ? length : 4
                        radius: 2
                        x: edge === "left" ? -7 : edge === "right" ? parent.width + 3 : (parent.width - width) / 2
                        y: edge === "top" ? -7 : edge === "bottom" ? parent.height + 3 : (parent.height - height) / 2
                        color: button.active ? taskbar.activeColor : taskbar.dotColor
                        opacity: button.windows.length > 0 ? 1 : 0

                        Behavior on width {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Behavior on height {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 160 }
                        }
                    }
                }
            }
        }
    }
}
