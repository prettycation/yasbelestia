import QtQuick
import Yasb

// Keep existing settings, notes, agenda, wallpaper data and timer state when the fork gets its own addon ID.
QtObject {
    required property string widget
    function file(name: string): string {
        return FileStore.resolve("%LOCALAPPDATA%/YASB/data/ashbornxs.yasbelestia/" + widget + "/" + name)
    }
}
