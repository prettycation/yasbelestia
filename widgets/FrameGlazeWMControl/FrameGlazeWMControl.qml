pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Yasb
import Yasb.Bar
import Yasb.Themes

// GlazeWM's native control panel. The indicator describes the focused container's split,
// not a simulated whole-workspace layout.
Item {
    id: control

    required property BarBase bar
    readonly property Theme theme: bar.theme
    property int iconSize: 18
    property string configPath: FileStore.resolve(Environment.value("GLAZEWM_CONFIG_PATH") || "~/.glzr/glazewm/config.yaml")
    readonly property string installedCli: Environment.value("ProgramFiles") + "/glzr.io/GlazeWM/cli/glazewm.exe"
    property string cli: FileStore.exists(installedCli) ? installedCli : "glazewm"
    readonly property bool running: tiling.connected
    property string version: ""
    // Null means no valid pause-state response (e.g. an older GlazeWM version).
    property var paused: null
    property string problem: ""
    readonly property color stateColor: !running ? theme.colors.critical : paused === true ? theme.colors.warning : theme.colors.accent
    readonly property bool installed: running || version !== ""
    readonly property string direction: tiling.direction
    property font popupFont
    popupFont.family: theme.popup.font.family
    popupFont.pixelSize: 12

    implicitWidth: installed ? iconSize : 0
    implicitHeight: installed ? iconSize + 8 : 0
    visible: installed

    function invoke(args: var) {
        if (command.running)
            return
        problem = ""
        command.command = [cli, ...args]
        command.run()
    }

    function startManager() {
        invoke(FileStore.exists(configPath) ? ["start", "--config", configPath] : ["start"])
    }

    function refreshPause() {
        if (running && !pauseQuery.running)
            pauseQuery.run()
    }

    onRunningChanged: {
        if (running)
            refreshPause()
        else
            paused = null
    }

    GlazewmTiling {
        id: tiling
    }

    GlazewmBindingModes {
        id: bindingModes
    }

    Process {
        id: versionCheck
        command: [control.cli, "--version"]
        onFinished: code => {
            if (code === 0)
                control.version = output.trim()
        }
    }

    Process {
        id: pauseQuery
        command: [control.cli, "query", "paused"]
        onFinished: code => {
            if (!control.running)
                return
            try {
                const response = JSON.parse(output)
                control.paused = code === 0 && response.success && typeof response.data === "boolean" ? response.data : null
            } catch (e) {
                control.paused = null
            }
        }
        onFailed: control.paused = null
    }

    Process {
        id: command
        onFinished: code => {
            if (code !== 0)
                control.problem = qsTr("GlazeWM command failed")
            else if (output.trim() !== "") {
                try {
                    const response = JSON.parse(output)
                    if (response.success === false)
                        control.problem = response.error || qsTr("GlazeWM command failed")
                } catch (e) {
                    // The start command does not return an IPC response.
                }
            }
            control.refreshPause()
        }
        onFailed: error => control.problem = error
    }

    Process {
        id: editor
        command: ["notepad.exe", control.configPath]
    }

    Component.onCompleted: versionCheck.run()

    Timer {
        interval: 4000
        repeat: true
        running: control.running
        onTriggered: control.refreshPause()
    }

    component SplitIcon: Item {
        id: split
        property int size: control.iconSize
        property string direction: control.direction
        property color tint: control.stateColor
        implicitWidth: size
        implicitHeight: size

        Rectangle {
            anchors.fill: parent
            radius: 3
            color: Qt.alpha(split.tint, 0.16)
            border.color: split.tint
            border.width: 1.5
        }
        Rectangle {
            anchors.centerIn: parent
            width: split.direction === "horizontal" ? 2 : split.width - 4
            height: split.direction === "horizontal" ? split.height - 4 : 2
            color: split.tint
            radius: 1
            visible: split.direction === "horizontal" || split.direction === "vertical"
        }
    }

    SplitIcon {
        anchors.centerIn: parent
    }

    property Component popout: Component {
        ColumnLayout {
            spacing: 8

            RowLayout {
                spacing: 10
                SplitIcon { size: 28 }
                ColumnLayout {
                    spacing: 0
                    Text {
                        text: "GlazeWM"
                        color: control.theme.colors.text
                        font.family: control.popupFont.family
                        font.pixelSize: 15
                        font.weight: 600
                    }
                    Text {
                        text: control.version || qsTr("Version unknown")
                        color: control.theme.colors.textSecondary
                        font: control.popupFont
                    }
                }
            }
            Text {
                text: !control.running ? qsTr("Stopped")
                    : control.paused === true ? qsTr("Paused")
                    : control.paused === null ? qsTr("Connected")
                    : qsTr("Running")
                color: control.stateColor
                font: control.popupFont
            }
            Text {
                visible: control.running && bindingModes.active
                text: qsTr("Binding mode: %1").arg(bindingModes.displayName)
                color: control.theme.colors.textSecondary
                font: control.popupFont
            }
            GridLayout {
                columns: 2
                columnSpacing: 6
                rowSpacing: 6

                Repeater {
                    model: [
                        { label: qsTr("Start"), enabled: !control.running, args: [] },
                        { label: qsTr("Exit"), enabled: control.running && control.paused !== true, args: ["command", "wm-exit"] },
                        { label: qsTr("Reload config"), enabled: control.running && control.paused !== true, args: ["command", "wm-reload-config"] },
                        { label: control.paused === true ? qsTr("Resume") : control.paused === false ? qsTr("Pause") : qsTr("Toggle pause"),
                          enabled: control.running, args: ["command", "wm-toggle-pause"] },
                        { label: qsTr("Horizontal split"), enabled: control.running && control.direction !== "horizontal" && control.paused !== true,
                          args: ["command", "set-tiling-direction", "horizontal"] },
                        { label: qsTr("Vertical split"), enabled: control.running && control.direction !== "vertical" && control.paused !== true,
                          args: ["command", "set-tiling-direction", "vertical"] },
                        { label: qsTr("Toggle floating"), enabled: control.running && control.paused !== true, args: ["command", "toggle-floating"] },
                        { label: qsTr("Toggle fullscreen"), enabled: control.running && control.paused !== true, args: ["command", "toggle-fullscreen"] }
                    ]

                    delegate: Rectangle {
                        id: button
                        required property var modelData
                        readonly property bool usable: modelData.enabled && !command.running
                        Layout.fillWidth: true
                        implicitWidth: 110
                        implicitHeight: 30
                        radius: 8
                        color: !usable ? "transparent" : tap.pressed ? control.theme.colors.controlPressed
                            : hover.hovered ? control.theme.colors.controlHover : control.theme.colors.control
                        border.width: 1
                        border.color: control.theme.colors.controlBorder
                        opacity: usable ? 1 : 0.45
                        Text {
                            anchors.centerIn: parent
                            text: button.modelData.label
                            color: control.theme.colors.text
                            font: control.popupFont
                        }
                        HoverHandler {
                            id: hover
                            enabled: button.usable
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            id: tap
                            enabled: button.usable
                            onTapped: button.modelData.args.length ? control.invoke(button.modelData.args) : control.startManager()
                        }
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                radius: 8
                color: editorHover.hovered ? control.theme.colors.controlHover : control.theme.colors.control
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Edit config and keybindings")
                    color: control.theme.colors.text
                    font: control.popupFont
                }
                HoverHandler { id: editorHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: editor.start() }
            }
            Text {
                Layout.fillWidth: true
                visible: control.problem !== ""
                text: control.problem
                wrapMode: Text.Wrap
                color: control.theme.colors.critical
                font: control.popupFont
            }
        }
    }
}
