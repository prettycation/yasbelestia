pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

// The guide's Apps & taskbar settings: the app bar and Windows' taskbar
ColumnLayout {
    id: apps

    // The guide (FrameWelcome): its colours, checks and functions
    required property var guide

    component Setting: SettingCard {
        guide: apps.guide
    }

    spacing: 8

    Setting {
        title: qsTr("Favourites")
        description: qsTr("The apps you pinned, with their dividers and icons. Off shows only the open apps.")
        key: "appBarFavorites"
    }
    Setting {
        title: qsTr("Open apps")
        description: qsTr("The open apps that aren't favourites, after them. Off shows only the favourites.")
        key: "appBarOpen"
    }
    // The frame takes the taskbar's place
    Setting {
        title: qsTr("Windows' taskbar")
        description: qsTr("The frame takes its place. Shown, it sits over the frame's bottom edge; hiding itself, it still comes up at the screen's edge; hidden, it's gone while YASB runs, and comes back when YASB stops.")
        value: ThemeSettings.hideTaskbar ? "hidden" : apps.guide.taskbarAutoHide ? "auto" : "shown"
        options: [{ id: "shown", name: qsTr("Shown") }, { id: "auto", name: qsTr("Hides itself") }, { id: "hidden", name: qsTr("Hidden") }]
        onPicked: id => {
            ThemeSettings.set("hideTaskbar", id === "hidden")
            apps.guide.runTaskbar(id === "hidden" ? "" : id === "auto" ? "on" : "off", id === "hidden" ? "on" : "off")
        }
    }
}
