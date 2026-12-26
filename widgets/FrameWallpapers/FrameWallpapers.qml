pragma ComponentBehavior: Bound

import "../../layouts"
import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Yasb.Common
import Yasb
import Yasb.Bar
import Yasb.Themes
import "../FrameWelcome"

// Your wallpapers halfway down the screen under the pointer, opened with a hotkey, over the desktop. Pictures from
// folders, or Wallpaper Engine with your picture files beside it. Four layouts, picked in the guide or in the picker: a
// strip of tall cards from edge to edge, the picked one bigger (after skwd-wall, MIT, github.com/liixini/skwd-wall), with
// a panel under it; or, in the panel, a grid, a wall that keeps each picture's shape, or a honeycomb. A search, filters
// by favourites, folder and main colour, shuffling on a timer, and Wallhaven's pictures (wallhaven.cc), saved in a
// Wallhaven folder inside the wallpaper folder. A wallpaper goes on this screen or all of them, pictures after one of
// YASB's transitions; the theme then takes its colours with matugen.
// Arrows or the wheel move, Enter or a click on the picked one sets it, a click on another picks it, F or a right-click
// makes it a favourite, / searches, Escape closes. Your own picture files can be
// renamed (F2) and moved to the Recycle Bin (Delete, twice).
Item {
    id: picker

    required property BarBase bar
    readonly property Theme theme: bar.theme

    property string hotkey: ThemeSettings.wallpapersHotkey
    // Where the wallpapers come from: "folders" (pictures), "wallpaperengine", or "auto" for Wallpaper Engine when it
    // is installed and folders otherwise; folders: the folder, none for your Pictures folder. Set in the guide
    property string source: ThemeSettings.wallpaperSource
    property list<string> folders: ThemeSettings.wallpaperFolder !== "" ? [ThemeSettings.wallpaperFolder] : []
    property string engine: "C:/Program Files (x86)/Steam/steamapps/common/wallpaper_engine"
    property string playlist: "YASB"
    property string listScript: localPath(Qt.resolvedUrl("wallpaper-engine.ps1"))
    property string filesScript: localPath(Qt.resolvedUrl("wallpaper-files.ps1"))
    property string themeScript: localPath(Qt.resolvedUrl("../../matugen/apply.ps1"))
    readonly property string screenName: bar.screenName
    // Wallpaper Engine and Windows number screens in the order Qt lists them
    readonly property int monitor: Math.max(0, screenList().findIndex(screen => screen.name === screenName))
    readonly property int screenCount: screenList().length
    property bool engineFound: false
    readonly property bool engineMode: source === "wallpaperengine" || (source === "auto" && engineFound)
    property var engineItems: []
    property var selected: ({})
    // [{ title, preview, key, group, kind }]: key is what favourites keep, group the folder it is in, kind "engine",
    // "picture" (a file Windows sets) or "haven"; Wallhaven's also have full, aspect and colour
    readonly property var items: engineMode
        ? engineItems.map(item => ({ title: item.title, preview: item.preview, key: item.folder, group: "", kind: "engine" }))
            .concat(saved.images.map(image => ({ title: image.name, preview: image.path, key: image.path, group: "Wallhaven", kind: "picture" })))
        : library.images.map(image => ({ title: image.name, preview: image.path, key: image.path, kind: "picture",
            group: image.path.replace(/\\/g, "/").split("/").slice(-2, -1)[0] ?? "" }))
    readonly property var groups: [...new Set(items.map(item => item.group).filter(group => group !== ""))].sort()

    // "library" (your wallpapers) or "wallhaven"
    property string view: "library"
    // library: "all", "favorites", "engine" or "local" (with Wallpaper Engine) or a folder's name, and the search
    property string filter: "all"
    property string query: ""
    // A main colour to show only, "" for any
    property string colourFilter: ""
    readonly property var shown: view === "wallhaven" ? haven
        : items.filter(item => (filter === "all" || (filter === "favorites" ? favorites.includes(item.key)
            : filter === "engine" ? item.kind === "engine" : filter === "local" ? item.kind === "picture" : item.group === filter))
            && (colourFilter === "" || colourOf(item) === colourFilter)
            && item.title.toLowerCase().includes(query.trim().toLowerCase()))
    // With Wallpaper Engine, a saved picture when Windows shows one on this screen (Wallpaper Engine closed there)
    readonly property string appliedKey: engineMode ? (saved.images[savedIndex]?.path ?? selected["Monitor" + monitor] ?? "")
        : (library.images[appliedIndex]?.path ?? "")
    property int appliedIndex: -1
    property int savedIndex: -1
    // Where Wallhaven pictures are saved, from wallpaper-files.ps1
    property string savedFolder: ""
    // The picked wallpaper, kept by key, so the view stays on it when the list changes
    property string pickedKey: ""
    readonly property int pickedIndex: shown.findIndex(item => item.key === pickedKey)
    readonly property var picked: shown[pickedIndex] ?? null
    property int lastIndex: 0
    // Set while sync() moves the pick to the nearest one, which it then syncs itself
    property bool nearest: false
    property bool moved: false
    // Set when the picker closes
    property var pending: null

    // Wallhaven: [{ title, preview, key, full, kind, aspect, colour }], only pictures safe for work
    property var haven: []
    // Wallhaven's full pictures waiting for wallpaper-files.ps1 to shrink them into the cache ([{ url, w, h }]), and a
    // count raised as each lands, so the slices look again
    property var sharpQueue: []
    property int sharpLanded: 0
    property string havenQuery: ""
    property int havenPage: 0
    property int havenLastPage: 1
    property bool havenLoading: false
    property string havenError: ""
    // The search in flight; an answer to any other is dropped, so a slow old one can't replace a newer list
    property var havenRequest: null
    // Its filters, kept with the favourites: General, Anime, People as "1"/"0", the order, the order's time span, the
    // shapes and the smallest size ("" for any)
    property string havenCategories: "111"
    property string havenSorting: "toplist"
    property string havenRange: "1M"
    property string havenRatio: ""
    property string havenMinimum: Screen.width * Screen.devicePixelRatio >= 3840 ? "3840x2160"
        : Screen.width * Screen.devicePixelRatio >= 2560 ? "2560x1440" : "1920x1080"
    // Random's order, kept while its pages load
    property string havenSeed: ""
    readonly property var havenSortings: [
        { id: "toplist", name: qsTr("Top") }, { id: "hot", name: qsTr("Hot") }, { id: "date_added", name: qsTr("Latest") },
        { id: "random", name: qsTr("Random") }, { id: "views", name: qsTr("Views") }, { id: "favorites", name: qsTr("Favourites") }
    ]
    readonly property list<string> havenRanges: ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
    readonly property var havenRatios: [
        { id: "", name: qsTr("Any shape") }, { id: "16x9,16x10", name: qsTr("Wide") },
        { id: "21x9,32x9", name: qsTr("Ultrawide") }, { id: "9x16,10x16", name: qsTr("Portrait") }
    ]
    readonly property var havenMinimums: [
        { id: "", name: qsTr("Any size") }, { id: "1920x1080", name: "1080p+" },
        { id: "2560x1440", name: "1440p+" }, { id: "3840x2160", name: "4K" }
    ]

    // Kept in this widget's data folder, apart from the theme's settings
    readonly property ThemeDataFolder dataFolder: ThemeDataFolder { widget: "FrameWallpapers" }
    readonly property string dataFile: dataFolder.file("wallpapers.json")
    // Each wallpaper's width / height and main colour ({ key: { a, c } }), read once by wallpaper-files.ps1
    readonly property string analysisFile: dataFolder.file("analysis.json")
    readonly property string queueFile: dataFolder.file("analysis-queue.json")
    property var analysis: ({})
    property var favorites: []
    // Minutes between shuffles, 0 for none; only the main screen's bar shuffles
    property int shuffleMinutes: 0
    readonly property list<int> shuffleChoices: [0, 15, 30, 60]
    // "all" screens, this "screen", or one screen by its number in screenList()
    property string target: "all"
    readonly property int targetIndex: target === "all" ? -1 : target === "screen" ? monitor
        : Math.min(Number(target), screenCount - 1)

    // "slices", "grid", "wall" or "hex", from the guide's settings
    readonly property string layout: ["slices", "grid", "wall", "hex"].includes(ThemeSettings.wallpaperLayout)
        ? ThemeSettings.wallpaperLayout : "slices"
    readonly property var layouts: [
        { id: "slices", glyph: "view_carousel", name: qsTr("Slices") },
        { id: "grid", glyph: "grid_view", name: qsTr("Grid") },
        { id: "wall", glyph: "dashboard", name: qsTr("Wall") },
        { id: "hex", glyph: "hexagon", name: qsTr("Honeycomb") }
    ]
    readonly property var transitions: [
        { id: "circle", name: qsTr("Circle") }, { id: "circle_top", name: qsTr("Circle from the top") },
        { id: "diamond", name: qsTr("Diamond") }, { id: "split", name: qsTr("Split") }, { id: "zoom", name: qsTr("Zoom") },
        { id: "hyperspeed", name: qsTr("Hyperspeed") }, { id: "sweep", name: qsTr("Sweep") }, { id: "", name: qsTr("No transition") }
    ]
    // The colours to filter by: how each shows, and the colour Wallhaven searches for it
    readonly property var colours: [
        { id: "red", swatch: "#e5484d", haven: "cc0000" }, { id: "orange", swatch: "#f76b15", haven: "ff6600" },
        { id: "yellow", swatch: "#ffc53d", haven: "ffcc33" }, { id: "green", swatch: "#46a758", haven: "77cc33" },
        { id: "cyan", swatch: "#00a2c7", haven: "66cccc" }, { id: "blue", swatch: "#3e63dd", haven: "0066cc" },
        { id: "purple", swatch: "#8e4ec6", haven: "663399" }, { id: "pink", swatch: "#d6409f", haven: "ea4c88" },
        { id: "light", swatch: "#e8e8e8", haven: "ffffff" }, { id: "dark", swatch: "#2b2b2b", haven: "000000" }
    ]

    // The strip's slices, cut at an angle; the picked one taller, and as wide as its picture's proportions make it
    // within these
    property int sliceHeight: 340
    property int sliceWidth: 80
    property int pickedHeight: 440
    property int wideWidth: 780
    readonly property real pickedWidth: Math.max(sliceWidth * 3, Math.min(wideWidth, Math.round(pickedHeight * aspectOf(picked))))
    // How far the top edge leans over the bottom one, for a slice sliceHeight tall; taller ones lean as much more, so
    // every edge keeps the same angle
    property int skew: 44
    property int sliceGap: 6
    // The grid, wall and honeycomb: their height, the grid's narrowest card, the wall's row height and the honeycomb's
    // cell width
    property int viewHeight: 420
    property int cardWidth: 200
    property int rowHeight: 160
    property int hexWidth: 150
    property int cardSpacing: 12
    property int cardRadius: 12
    // The curves where the panel meets the bottom bar, and its corners away from it
    property real fillet: 18
    property real cornerRadius: 28
    property real padding: 16
    property int openDuration: 380
    property color panelColor: bar.color
    property color textColor: theme.colors.text
    property color secondaryColor: theme.colors.textSecondary
    property color placeholderColor: theme.colors.backgroundSecondary
    property color accentColor: theme.colors.accent
    property color chipColor: theme.colors.control
    property font nameFont
    nameFont.family: theme.popup.font.family
    nameFont.pixelSize: 12
    property font iconFont
    iconFont.family: theme.popup.iconFont.family

    implicitWidth: 0
    implicitHeight: 0

    Component.onCompleted: {
        const kept = JSON.parse(FileStore.read(dataFile) || "{}")
        favorites = kept.favorites ?? []
        shuffleMinutes = kept.shuffleMinutes ?? 0
        target = kept.target ?? "all"
        const filters = kept.wallhaven ?? {}
        havenCategories = /^[01]{3}$/.test(filters.categories) && filters.categories !== "000" ? filters.categories : havenCategories
        havenSorting = havenSortings.some(s => s.id === filters.sorting) ? filters.sorting : havenSorting
        havenRange = havenRanges.includes(filters.range) ? filters.range : havenRange
        havenRatio = havenRatios.some(r => r.id === filters.ratio) ? filters.ratio : havenRatio
        havenMinimum = havenMinimums.some(m => m.id === filters.minimum) ? filters.minimum : havenMinimum
        analysis = JSON.parse(FileStore.read(analysisFile) || "{}")
        where.run()
        if (source !== "folders")
            listing.run()
        else
            library.refresh()
    }
    Component.onDestruction: overlay.hide()

    onPickedKeyChanged: {
        confirmDelete = ""
        if (!nearest)
            sync()
    }
    onItemsChanged: {
        followRename()
        analyseLater.restart()
    }
    onShownChanged: fill()
    onLayoutChanged: Qt.callLater(() => picker.sync(true))
    onRowModelChanged: Qt.callLater(() => picker.sync(true))

    function localPath(url: url): string {
        return decodeURIComponent(url.toString().replace("file:///", ""))
    }

    function screenList(): var {
        const screens = Qt.application.screens
        const list = []
        for (let i = 0; i < screens.length; i++)
            list.push(screens[i])
        return list
    }

    function remote(path: string): bool {
        return path.startsWith("http")
    }

    function previewUrl(path: string): string {
        return path === "" ? "" : remote(path) ? path : "file:///" + path
    }

    function colourOf(item: var): string {
        return item?.colour ?? analysis[item?.key ?? ""]?.c ?? ""
    }

    function aspectOf(item: var): real {
        return item?.aspect || analysis[item?.key ?? ""]?.a || 16 / 9
    }

    // A colour's place among the filter's, from its hex code, as wallpaper-files.ps1 sorts pictures
    function colourName(hex: string): string {
        const value = parseInt(hex.replace("#", ""), 16)
        const c = Qt.rgba((value >> 16 & 255) / 255, (value >> 8 & 255) / 255, (value & 255) / 255, 1)
        if (c.hsvSaturation * c.hsvValue < 0.12)
            return c.hsvValue >= 0.5 ? "light" : "dark"
        const hue = c.hsvHue * 360
        return hue < 15 || hue >= 345 ? "red" : hue < 45 ? "orange" : hue < 70 ? "yellow" : hue < 165 ? "green"
            : hue < 195 ? "cyan" : hue < 255 ? "blue" : hue < 290 ? "purple" : "pink"
    }

    // The slices' and the grid's rows: a longer list that starts the same (Wallhaven's next page) is only added to, so
    // it doesn't jump. Every row is checked: a list that only started and ended the same kept the old rows between.
    // The view is put back on the picked one either way, as a new list can leave it on a place that's gone
    function fill() {
        let n = rows.count
        for (let i = 0; i < n; i++)
            if (i >= shown.length || rows.get(i).key !== shown[i].key)
                n = 0
        if (n === 0)
            rows.clear()
        for (let i = n; i < shown.length; i++)
            rows.append({ title: shown[i].title, preview: shown[i].preview, key: shown[i].key, full: shown[i].full ?? "" })
        const extended = n > 0
        Qt.callLater(() => picker.sync(!extended))
    }

    // The wall's and the honeycomb's rows: [{ height, items: [{ i, x, w, h }] }], i being the place in shown
    readonly property real innerWidth: overlay.cardWidth - 2 * padding
    readonly property var rowModel: {
        if (layout === "wall") {
            const result = []
            let row = [], sum = 0
            const close = height => {
                let x = 0
                result.push({ height: height + cardSpacing, items: row.map(t => {
                    const w = Math.round(height * t.a)
                    const tile = { i: t.i, x: x, w: w, h: height }
                    x += w + cardSpacing
                    return tile
                }) })
                row = []
                sum = 0
            }
            shown.forEach((item, i) => {
                const a = Math.max(0.4, Math.min(3.5, aspectOf(item)))
                row.push({ i: i, a: a })
                sum += a
                // Full: stretched or squeezed to fill the width exactly
                if (sum * rowHeight + cardSpacing * (row.length - 1) >= innerWidth)
                    close((innerWidth - cardSpacing * (row.length - 1)) / sum)
            })
            if (row.length > 0)
                close(rowHeight)
            return result
        }
        if (layout === "hex") {
            // Pointy-topped hexagons, each row tucked into the one above and every other one shifted half a cell
            const w = hexWidth, h = Math.round(hexWidth * 1.1547)
            const columns = Math.max(1, Math.floor((innerWidth - w / 2) / w))
            const offset = (innerWidth - (columns + 0.5) * w) / 2
            const result = []
            for (let start = 0, r = 0; start < shown.length; start += columns, r++)
                result.push({ height: Math.round(h * 0.75) + 4, items: shown.slice(start, start + columns).map((item, j) => ({
                    i: start + j, x: offset + j * w + (r % 2 ? w / 2 : 0), w: w - 4, h: h - 4 })) })
            return result
        }
        return []
    }

    // Renaming and deleting your own picture files: the one asked to delete once, and a renamed one to pick when the
    // folders are read again
    property bool renaming: false
    property string confirmDelete: ""
    property string renamedTo: ""

    function samePath(a: string, b: string): bool {
        return a.replace(/\\/g, "/").toLowerCase() === b.replace(/\\/g, "/").toLowerCase()
    }

    function refreshLocal() {
        if (engineMode)
            saved.refresh()
        else
            library.refresh()
    }

    // A full Wallhaven picture shrunk to a shown size, kept across restarts in the data folder's cache
    function sharpFile(url: string, size: size): string {
        return dataFile.replace(/[\\/][^\\/]*$/, "/cache/") + url.split("/").pop().replace(/\.\w+$/, "")
            + "_" + size.width + "x" + size.height + ".jpg"
    }

    // Queues one to be cached, or drops it when it scrolled away first; the picked one goes first
    function wantSharp(url: string, size: size, wanted: bool) {
        const rest = sharpQueue.filter(s => s.url !== url)
        sharpQueue = wanted ? rest.concat([{ url: url, w: size.width, h: size.height }]) : rest
        if (cacher.running || sharpQueue.length === 0)
            return
        const next = sharpQueue.find(s => s.url === picked?.full) ?? sharpQueue[0]
        sharpQueue = sharpQueue.filter(s => s !== next)
        cacher.command = filesCommand(["-Cache", next.url, "-Size", next.w + "x" + next.h,
            "-To", sharpFile(next.url, Qt.size(next.w, next.h))])
        cacher.run()
    }

    function filesCommand(args: var): var {
        return ["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", filesScript].concat(args)
    }

    function startRename() {
        if (picked?.kind !== "picture" || view !== "library")
            return
        renaming = true
        renameField.text = picked.title
        renameField.selectAll()
        renameField.forceActiveFocus()
    }

    function rename(name: string) {
        renaming = false
        keys.forceActiveFocus()
        if (picked?.kind !== "picture" || name.trim() === "" || name.trim() === picked.title)
            return
        fileOp.from = picked.key
        fileOp.kind = "rename"
        fileOp.command = filesCommand(["-Rename", picked.key, "-To", name.trim()])
        fileOp.run()
    }

    // A first press asks, a second one moves it to the Recycle Bin
    function remove() {
        if (picked?.kind !== "picture" || view !== "library")
            return
        if (confirmDelete !== pickedKey) {
            confirmDelete = pickedKey
            return
        }
        confirmDelete = ""
        const gone = pickedKey
        const next = shown[pickedIndex + 1] ?? shown[pickedIndex - 1]
        fileOp.from = gone
        fileOp.kind = "delete"
        fileOp.command = filesCommand(["-Delete", gone])
        fileOp.run()
        if (favorites.includes(gone)) {
            favorites = favorites.filter(f => f !== gone)
            save()
        }
        if (next)
            pickedKey = next.key
    }

    // After a rename: the view follows the new file once it is listed
    function followRename() {
        if (renamedTo === "")
            return
        const found = items.find(item => samePath(item.key, renamedTo))
        if (!found)
            return
        renamedTo = ""
        pickedKey = found.key
    }

    function savedFile(id: string): string {
        return saved.images.find(image => image.name === "wallhaven-" + id)?.path
            ?? library.images.find(image => image.name === "wallhaven-" + id)?.path ?? ""
    }

    function save() {
        FileStore.write(dataFile, JSON.stringify({ favorites: favorites, shuffleMinutes: shuffleMinutes, target: target,
            wallhaven: { categories: havenCategories, sorting: havenSorting, range: havenRange, ratio: havenRatio, minimum: havenMinimum } },
            null, 2))
    }

    function toggleFavorite(key: string) {
        if (key === "" || view === "wallhaven")
            return
        favorites = favorites.includes(key) ? favorites.filter(f => f !== key) : favorites.concat([key])
        save()
    }

    // The wallpapers not read yet, on the main screen's bar only, so the bars don't all do it
    function analyse() {
        if (monitor !== 0 || analyser.running)
            return
        const todo = items.filter(item => analysis[item.key] === undefined).map(item => ({ key: item.key, file: item.preview }))
        if (todo.length === 0)
            return
        FileStore.write(queueFile, JSON.stringify(todo))
        analyser.run()
    }

    function toggle() {
        if (overlay.visible && !exit.running)
            close()
        else
            open()
    }

    function open() {
        exit.stop()
        pending = null
        view = "library"
        moved = false
        if (source !== "folders")
            listing.run()
        refreshLocal()
        if (monitor !== 0)
            analysis = JSON.parse(FileStore.read(analysisFile) || "{}")
        pickedKey = appliedKey
        overlay.place()
        overlay.show()
        overlay.raise()
        overlay.requestActivate()
        keys.forceActiveFocus()
        enter.restart()
        Qt.callLater(() => picker.sync(true))
    }

    function close() {
        if (!overlay.visible || exit.running)
            return
        renaming = false
        enter.stop()
        exit.restart()
    }

    // Puts the view on the picked wallpaper, or the nearest one when the filters hid it
    function sync(jump) {
        if (shown.length === 0)
            return
        // Not pickedIndex: this runs from onPickedKeyChanged, which can come before that binding catches up, and then
        // the strip marks the one picked before (a step behind, so the first and last only showed after a step back)
        const index = shown.findIndex(item => item.key === pickedKey)
        if (index < 0) {
            // onPickedKeyChanged syncs again, but without the jump: a new list slid in from the old one's place
            nearest = true
            pickedKey = shown[Math.max(0, Math.min(lastIndex, shown.length - 1))].key
            nearest = false
            return sync(jump)
        }
        lastIndex = index
        if (layout === "slices") {
            strip.currentIndex = index
            centre(jump)
        } else if (layout === "grid") {
            cards.currentIndex = index
            cards.positionViewAtIndex(index, GridView.Contain)
        } else {
            const row = rowModel.findIndex(r => r.items.some(t => t.i === index))
            if (row >= 0)
                tiles.positionViewAtIndex(row, ListView.Contain)
        }
        if (view === "wallhaven" && index >= shown.length - 4)
            searchHaven(false)
    }

    // Scrolls so the picked slice sits in the middle. Every slot in the strip is as wide (the picked slice draws wider over
    // its own, see Slice), so the list places even the ones it hasn't made right: with slots of changing widths it only
    // estimated, and drifted hundreds of pixels by the ends. Its own place, not index × width: a new list doesn't
    // always start at 0 (after a long list scrolled far, a short one's first slot was 600 px further left)
    function centre(jump) {
        if (layout !== "slices" || strip.currentIndex < 0)
            return
        strip.forceLayout()
        const slot = strip.currentItem
        if (!slot)
            return
        strip.snap = !!jump
        strip.contentX = slot.x + slot.width / 2 - strip.width / 2
        strip.snap = false
    }

    function step(by: int) {
        const next = shown[Math.max(0, Math.min(shown.length - 1, pickedIndex + by))]
        if (next) {
            moved = true
            pickedKey = next.key
        }
    }

    // Up or down a row of the wall or the honeycomb, to the one nearest above or below
    function stepRow(by: int) {
        const row = rowModel.findIndex(r => r.items.some(t => t.i === pickedIndex))
        const next = rowModel[row + by]
        if (row < 0 || !next)
            return
        const here = rowModel[row].items.find(t => t.i === pickedIndex)
        const centreOf = t => t.x + t.w / 2
        let best = next.items[0]
        for (const t of next.items)
            if (Math.abs(centreOf(t) - centreOf(here)) < Math.abs(centreOf(best) - centreOf(here)))
                best = t
        moved = true
        pickedKey = shown[best.i].key
    }

    function keyPressed(event: var) {
        const vertical = layout === "grid" ? cards.columns : 0
        if (event.key === Qt.Key_Left)
            step(-1)
        else if (event.key === Qt.Key_Right)
            step(1)
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            const by = event.key === Qt.Key_Up ? -1 : 1
            if (vertical > 0)
                step(by * vertical)
            else if (layout === "wall" || layout === "hex")
                stepRow(by)
            else
                step(by)
        } else if (event.key === Qt.Key_Home)
            step(-shown.length)
        else if (event.key === Qt.Key_End)
            step(shown.length)
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            apply(picked)
        else if (event.key === Qt.Key_F)
            toggleFavorite(pickedKey)
        else if (event.key === Qt.Key_F2)
            startRename()
        else if (event.key === Qt.Key_Delete)
            remove()
        else if (event.key === Qt.Key_Slash)
            search.forceActiveFocus()
        else if (event.key === Qt.Key_Escape)
            close()
        else
            return
        event.accepted = true
    }

    function showView(name: string) {
        view = name
        search.text = name === "wallhaven" ? havenQuery : query
        // Again when the last search failed or never finished, else the list stays as it went
        if (name === "wallhaven" && (haven.length === 0 || havenError !== ""))
            searchHaven(true)
        else
            pickedKey = name === "library" ? appliedKey
                : (haven.find(w => picker.appliedKey.includes("wallhaven-" + w.key))?.key ?? haven[0]?.key ?? "")
    }

    function pickColour(id: string) {
        colourFilter = colourFilter === id ? "" : id
        moved = true
        if (view === "wallhaven")
            searchHaven(true)
    }

    // Changes one of Wallhaven's filters, keeps it and searches again
    function setHavenFilter(name: string, value: string) {
        picker[name] = value
        save()
        moved = true
        searchHaven(true)
    }

    // A new search from the first page, or the next page of the last one. A new search replaces one still loading: it
    // used to be dropped, and the list stayed on the old filters, or empty when there was none yet
    function searchHaven(fresh: bool) {
        if (!fresh && (havenLoading || havenPage >= havenLastPage))
            return
        const old = havenRequest
        havenRequest = null
        if (old)
            old.abort()
        const page = fresh ? 1 : havenPage + 1
        const query = encodeURIComponent(havenQuery.trim())
        const colour = colours.find(c => c.id === colourFilter)?.haven ?? ""
        if (fresh)
            havenSeed = Math.random().toString(36).slice(2, 8).padEnd(6, "0")
        const url = `https://wallhaven.cc/api/v1/search?q=${query}&purity=100&categories=${havenCategories}&sorting=${havenSorting}`
            + (havenSorting === "toplist" ? `&topRange=${havenRange}` : "") + (havenSorting === "random" ? `&seed=${havenSeed}` : "")
            + (havenMinimum !== "" ? `&atleast=${havenMinimum}` : "") + (havenRatio !== "" ? `&ratios=${havenRatio}` : "")
            + (colour !== "" ? `&colors=${colour}` : "") + `&page=${page}`
        havenLoading = true
        havenError = ""
        const request = new XMLHttpRequest()
        havenRequest = request
        havenTimeout.restart()
        request.onreadystatechange = () => {
            if (request.readyState !== XMLHttpRequest.DONE || picker.havenRequest !== request)
                return
            picker.havenRequest = null
            havenTimeout.stop()
            picker.havenLoading = false
            if (request.status === 429) {
                picker.havenError = qsTr("Too many searches, try again in a minute")
                return
            }
            try {
                const result = JSON.parse(request.responseText)
                if (!Array.isArray(result.data))
                    throw new Error(request.status)
                const found = (result.data ?? []).map(w => ({ title: w.resolution, preview: w.thumbs.large, key: w.id,
                    full: w.path, kind: "haven", group: "Wallhaven", aspect: parseFloat(w.ratio) || 16 / 9,
                    colour: w.colors?.length > 0 ? picker.colourName(w.colors[0]) : "" }))
                picker.havenPage = page
                picker.havenLastPage = result.meta?.last_page ?? page
                picker.haven = fresh ? found : picker.haven.concat(found)
                // Not when it answers after going back to the library, which would lose the picked one there
                if (fresh && picker.view === "wallhaven")
                    picker.pickedKey = picker.haven[0]?.key ?? ""
            } catch (error) {
                picker.havenError = qsTr("Wallhaven didn't answer")
            }
        }
        request.open("GET", url)
        request.send()
    }

    // Sets it once the picker is gone, so YASB's transition plays over the desktop rather than behind the picker
    function apply(item: var) {
        if (!item)
            return
        pending = item
        close()
    }

    function commit(item: var) {
        if (item.kind === "haven") {
            const file = savedFile(item.key)
            if (file !== "")
                setPicture(file)
            else
                download(item, true)
        } else if (item.kind === "picture") {
            setPicture(item.preview)
        } else {
            savedIndex = -1
            const project = engineItems.find(e => e.folder === item.key)?.project ?? ""
            runEngine(setter, ["-control", "openWallpaper", "-file", project], false)
            if (coversMain)
                recolour(item.preview)
            const now = Object.assign({}, selected)
            for (const m of targetMonitors())
                now["Monitor" + m] = item.key
            selected = now
        }
    }

    // The screens a wallpaper goes on, by Windows' numbers
    function targetMonitors(): var {
        return target === "all" ? screenList().map((screen, i) => i) : [targetIndex]
    }
    readonly property bool coversMain: target === "all" || targetIndex === 0

    // Runs wallpaper64.exe with these arguments once for each target screen. wallpaper64.exe starts Wallpaper Engine
    // when it isn't running and returns before it is done: `ifRunning` skips it then, and gives it a moment to let go
    // of the desktop before Windows' wallpaper is set under it
    function runEngine(process: var, args: var, ifRunning: bool) {
        const quote = text => "'" + String(text).replace(/'/g, "''") + "'"
        const exe = quote(engine + "/wallpaper64.exe")
        const run = targetMonitors().map(m => `& ${exe} ${args.map(quote).join(" ")} -monitor ${m}`).join("; ")
        process.command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ifRunning
            ? `if (Get-Process wallpaper32, wallpaper64 -ErrorAction SilentlyContinue) { ${run}; Start-Sleep -Milliseconds 800 }`
            : run]
        process.run()
    }

    // Saves a Wallhaven picture in the saved folder, and sets it when asked
    function download(item: var, andSet: bool) {
        if (!item || savedFolder === "" || downloader.running)
            return
        downloader.command = filesCommand(["-Folder", ThemeSettings.wallpaperFolder, "-Download", item.full])
        downloader.andSet = andSet
        downloader.run()
    }

    // A picture file: with Wallpaper Engine, it stops on those screens first, so Windows' wallpaper shows
    function setPicture(path: string) {
        if (engineMode) {
            closer.path = path
            runEngine(closer, ["-control", "closeWallpaper"], true)
        } else {
            place(path)
        }
        if (coversMain)
            recolour(path)
    }

    // Every screen with the transition, or only this one, which Windows sets at once
    function place(path: string) {
        if (target === "all" || screenCount < 2)
            library.setWallpaper(path)
        else
            library.setWallpaperOn(path, targetIndex)
    }

    // matugen/apply.ps1 from a picture
    function recolour(image: string) {
        recolourer.command = ["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", themeScript,
            "-Scheme", ThemeSettings.scheme, "-Mode", ThemeSettings.schemeMode, "-Image", image]
        recolourer.run()
    }

    // Favourites when there are any, every wallpaper otherwise, never the one shown
    function shuffle() {
        const pool = items.filter(item => (favorites.length === 0 || favorites.includes(item.key)) && item.key !== appliedKey)
        if (pool.length === 0)
            return
        const item = pool[Math.floor(Math.random() * pool.length)]
        if (overlay.visible)
            apply(item)
        else
            commit(item)
    }

    Hotkey {
        keys: picker.hotkey
        screen: "cursor"
        onActivated: picker.toggle()
    }

    Timer {
        interval: Math.max(1, picker.shuffleMinutes) * 60000
        running: picker.shuffleMinutes > 0 && picker.monitor === 0
        repeat: true
        onTriggered: picker.shuffle()
    }

    Timer {
        id: analyseLater

        interval: 2000
        onTriggered: picker.analyse()
    }

    // A search that never answers would leave Wallhaven "searching" with nothing, and every next page refused
    Timer {
        id: havenTimeout

        interval: 15000
        onTriggered: {
            const request = picker.havenRequest
            picker.havenRequest = null
            request?.abort()
            picker.havenLoading = false
            picker.havenError = qsTr("Wallhaven didn't answer")
        }
    }

    WallpaperLibrary {
        id: library

        folders: picker.folders
        transition: ThemeSettings.wallpaperTransition
        onCurrentChanged: picker.appliedIndex = currentIndex(picker.screenName)
        onImagesChanged: picker.appliedIndex = currentIndex(picker.screenName)
    }

    // The saved Wallhaven pictures, read apart only with Wallpaper Engine (the library has them otherwise)
    WallpaperLibrary {
        id: saved

        folders: picker.engineMode && picker.savedFolder !== "" ? [picker.savedFolder] : []
        onCurrentChanged: picker.savedIndex = picker.engineMode ? currentIndex(picker.screenName) : -1
        onImagesChanged: picker.savedIndex = picker.engineMode ? currentIndex(picker.screenName) : -1
    }

    ListModel {
        id: rows
    }

    Process {
        id: where

        command: picker.filesCommand(["-Folder", ThemeSettings.wallpaperFolder, "-Where"])
        onFinished: {
            picker.savedFolder = String(output).trim().split(/\r?\n/).pop()
            Qt.callLater(() => picker.refreshLocal())
        }
        onFailed: console.warn("Finding the Wallhaven folder failed:", error)
    }

    Process {
        id: listing

        command: ["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File",
            picker.listScript, "-Engine", picker.engine, "-Playlist", picker.playlist]
        onFinished: {
            try {
                const result = JSON.parse(String(output).replace(/^\ufeff/, ""))
                picker.engineItems = result.items ?? []
                picker.engineFound = picker.engineItems.length > 0
                picker.selected = result.selected ?? {}
                if (!picker.engineFound)
                    library.refresh()
                // Opened before the list came: go to what the screen shows, unless you already moved
                if (overlay.visible && !picker.moved && picker.view === "library") {
                    picker.pickedKey = picker.appliedKey
                    Qt.callLater(() => picker.sync(true))
                }
            } catch (error) {
                console.warn("Reading Wallpaper Engine's wallpapers failed:", error)
            }
        }
        onFailed: console.warn("Listing Wallpaper Engine's wallpapers failed:", error)
    }

    Process {
        id: analyser

        command: picker.filesCommand(["-Analyse", picker.queueFile])
        timeout: 600000
        format: "json"
        onFinished: {
            picker.analysis = Object.assign({}, picker.analysis, data ?? {})
            FileStore.write(picker.analysisFile, JSON.stringify(picker.analysis))
        }
        onFailed: console.warn("Reading the wallpapers' colours failed:", error)
    }

    Process {
        id: setter

        onFailed: console.warn("Setting the wallpaper failed:", error)
    }

    Process {
        id: closer

        property string path

        onFinished: picker.place(path)
        onFailed: picker.place(path)
    }

    Process {
        id: downloader

        property bool andSet

        timeout: 120000
        onFinished: {
            const path = String(output).trim().split(/\r?\n/).pop()
            picker.refreshLocal()
            if (path !== "" && andSet)
                picker.setPicture(path)
            else if (path !== "")
                Notifier.toast("Wallhaven", qsTr("Saved with your wallpapers"))
        }
        onFailed: Notifier.toast("Wallhaven", qsTr("The download failed"))
    }

    Process {
        id: fileOp

        property string from
        // "rename" or "delete"
        property string kind

        onFinished: {
            const out = String(output).trim().split(/\r?\n/).pop()
            if (kind === "rename" && out !== "") {
                picker.renamedTo = out
                const kept = picker.favorites.find(f => picker.samePath(f, from))
                if (kept) {
                    picker.favorites = picker.favorites.map(f => f === kept ? out.replace(/\\/g, "/") : f)
                    picker.save()
                }
            }
            picker.refreshLocal()
        }
        onFailed: Notifier.toast("Wallpapers", kind === "rename"
            ? qsTr("Couldn't rename it: %1").arg(errorOutput.trim().split(/\r?\n/)[0] ?? "") : qsTr("Couldn't delete it"))
    }

    Process {
        id: cacher

        timeout: 60000
        // The next one starts once this one has fully stopped
        onFinished: {
            picker.sharpLanded++
            Qt.callLater(() => picker.wantSharp("", Qt.size(0, 0), false))
        }
        onFailed: Qt.callLater(() => picker.wantSharp("", Qt.size(0, 0), false))
    }

    Process {
        id: recolourer

        onFailed: console.warn("Recolouring failed:", error)
    }

    // What shows when nothing does
    component EmptyNote: Text {
        visible: picker.shown.length === 0 || (picker.havenError !== "" && picker.view === "wallhaven")
        text: picker.havenError !== "" && picker.view === "wallhaven" ? picker.havenError
            : picker.view === "wallhaven" ? (picker.havenLoading ? qsTr("Searching Wallhaven…") : qsTr("Nothing found"))
            : picker.filter === "favorites" && picker.query === "" && picker.colourFilter === "" ? qsTr("No favourites yet: F or a right-click marks one")
            : qsTr("Nothing matches")
        color: picker.secondaryColor
        font.family: picker.nameFont.family
        font.pixelSize: 13
    }

    component Chip: Rectangle {
        id: chip

        property string text
        property string glyph
        property string tip
        property bool on: false
        signal clicked

        implicitWidth: text === "" ? 30 : row.implicitWidth + 20
        implicitHeight: 30
        radius: 15
        color: on ? picker.accentColor : chipHover.hovered ? Qt.lighter(picker.chipColor, 1.35) : picker.chipColor
        ToolTip.visible: chipHover.hovered && tip !== ""
        ToolTip.text: tip
        ToolTip.delay: 500

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Row {
            id: row

            anchors.centerIn: parent
            spacing: 5

            Text {
                visible: chip.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.glyph
                color: chip.on ? picker.theme.colors.textOnAccent : picker.textColor
                font.family: picker.iconFont.family
                font.pixelSize: 17
            }
            Text {
                visible: chip.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.text
                color: chip.on ? picker.theme.colors.textOnAccent : picker.textColor
                font.family: picker.nameFont.family
                font.pixelSize: 12
            }
        }

        HoverHandler {
            id: chipHover

            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: chip.clicked()
        }
    }

    PopupWindow {
        id: overlay

        // The picker, for the slices and tiles in their own files, which don't see its id
        readonly property Item host: picker
        property real reveal: 0
        readonly property real cardWidth: Math.round(Math.min(1180, width * 0.74))
        readonly property bool sliced: picker.layout === "slices"
        // With the slices, the panel is one slim row, filters and actions; the rest shows when asked or while renaming
        property bool expanded: false
        readonly property bool compact: sliced && !expanded && !picker.renaming
        // Where the bottom bar starts: the panel grows up out of it
        readonly property real bottomLine: height - (picker.bar.frameWidth ?? 10)
        readonly property real shownDepth: card.height * reveal

        // The whole screen: the slices halfway down, the panel on the bottom bar
        function place() {
            const screen = picker.screenList()[picker.monitor]
            x = screen?.virtualX ?? 0
            y = screen?.virtualY ?? 0
            width = screen?.width ?? 1920
            height = screen?.height ?? 1080
        }

        function point(along: real, across: real): string {
            return `${(width - cardWidth) / 2 - picker.fillet + along} ${bottomLine - across}`
        }

        // Upside down, so a turn that curves away from the bar on the top edge does so here too
        function arc(radius: real, sweep: int, along: real, across: real): string {
            return `A ${radius} ${radius} 0 0 ${sweep} ${point(along, across)}`
        }

        // As the other panels: a curve into the bar at each end, round corners away from it
        function outline(): string {
            const d = shownDepth, s = picker.fillet, l = cardWidth
            if (d <= 0 || l <= 0)
                return ""
            const f = picker.fillet
            const c = Math.min(picker.cornerRadius, l / 2)
            const reach = f + c
            const run = d >= reach ? reach : Math.sqrt(reach * reach - (reach - d) * (reach - d))
            const meetAlong = run * f / reach
            const meetAcross = f + (d - c - f) * f / reach
            const first = s + c, last = s + l - c
            const path = [`M ${point(first - run, 0)}`]
            if (d >= reach)
                path.push(arc(f, 0, s, f), `L ${point(s, d - c)}`)
            else
                path.push(arc(f, 0, first - run + meetAlong, meetAcross))
            path.push(arc(c, 1, first, d), `L ${point(last, d)}`)
            if (d >= reach)
                path.push(arc(c, 1, s + l, d - c), `L ${point(s + l, f)}`)
            else
                path.push(arc(c, 1, last + run - meetAlong, meetAcross))
            path.push(arc(f, 0, last + run, 0), "Z")
            return path.join(" ")
        }

        transientParent: null
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.NoDropShadowWindowHint
        color: "transparent"
        title: "Frame Wallpapers"

        onActiveChanged: {
            if (!active && visible && !exit.running)
                picker.close()
        }

        NumberAnimation {
            id: enter

            target: overlay
            property: "reveal"
            to: 1
            duration: picker.openDuration
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            id: exit

            target: overlay
            property: "reveal"
            to: 0
            duration: picker.openDuration * 0.7
            easing.type: Easing.InCubic
            onFinished: {
                overlay.hide()
                const item = picker.pending
                picker.pending = null
                if (item)
                    picker.commit(item)
            }
        }

        // A click beside the slices or the panel closes it
        MouseArea {
            anchors.fill: parent
            onClicked: picker.close()
        }

        // Keys for the whole picker, while no field has them
        Item {
            id: keys

            focus: true
            Keys.onPressed: event => picker.keyPressed(event)
        }

        ListView {
            id: strip

            property bool snap: false

            visible: overlay.sliced
            y: Math.round((overlay.height - height) / 2)
            width: parent.width
            height: picker.pickedHeight + 8
            opacity: overlay.reveal
            transform: Translate { y: (1 - overlay.reveal) * 30 }
            orientation: ListView.Horizontal
            spacing: picker.sliceGap - picker.skew
            interactive: false
            // No highlight range: picker.centre() scrolls (a strict range picks the slice in the middle itself, which
            // near the ends isn't the picked one). Room before the first and after the last lets either reach the middle
            highlightFollowsCurrentItem: false
            header: Item { width: strip.width / 2; height: 1 }
            footer: Item { width: strip.width / 2; height: 1 }
            cacheBuffer: 1200
            model: overlay.sliced ? rows : null
            delegate: Slice {
                picker: overlay.host
            }

            Behavior on contentX {
                enabled: !strip.snap
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }

            // A notch is 120. Smooth wheels and touchpads send parts of one, and keep sending in the old direction as they
            // coast after a turn the other way: each part used to move a whole slice. Parts add up to a notch, on the
            // bigger axis, and a turn the other way starts again from nothing
            WheelHandler {
                property real held: 0

                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (event.phase === Qt.ScrollMomentum)
                        return
                    const delta = Math.abs(event.angleDelta.y) >= Math.abs(event.angleDelta.x) ? event.angleDelta.y : event.angleDelta.x
                    if (delta === 0)
                        return
                    if (Math.sign(delta) !== Math.sign(held))
                        held = 0
                    held += delta
                    while (Math.abs(held) >= 120) {
                        picker.step(held < 0 ? 1 : -1)
                        held -= 120 * Math.sign(held)
                    }
                }
            }
        }

        EmptyNote {
            visible: overlay.sliced && (picker.shown.length === 0 || (picker.havenError !== "" && picker.view === "wallhaven"))
            anchors.centerIn: strip
            color: "#ffffff"
            style: Text.Outline
            styleColor: Qt.alpha("#000000", 0.5)
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: picker.panelColor
                strokeWidth: -1

                PathSvg {
                    path: overlay.outline()
                }
            }
        }

        // Its contents ride on its top edge as it grows, cut off below the bar
        Item {
            x: (overlay.width - overlay.cardWidth) / 2
            y: overlay.bottomLine - overlay.shownDepth
            width: overlay.cardWidth
            height: overlay.shownDepth
            clip: true

            Item {
                id: card

                readonly property real viewHeight: overlay.sliced ? 0 : picker.viewHeight

                width: overlay.cardWidth
                height: overlay.compact ? 50 : picker.padding * 2 + 28 + 10 + (overlay.sliced ? 0 : viewHeight + 12) + 30 + 10 + 30
                opacity: overlay.reveal

                Behavior on height {
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }

                // Clicks on the panel stay on it
                MouseArea {
                    anchors.fill: parent
                }

                // The picked one's name, or the field renaming it
                Item {
                    id: titleRow

                    visible: !overlay.compact
                    x: picker.padding
                    y: picker.padding
                    width: parent.width - 2 * picker.padding
                    height: 28

                    Text {
                        visible: !picker.renaming
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: [picker.picked?.title ?? "", picker.picked?.kind === "engine" ? "Wallpaper Engine" : picker.picked?.group ?? "",
                            picker.picked?.key === picker.appliedKey ? qsTr("on the desktop") : ""].filter(part => part !== "").join("  ·  ")
                        elide: Text.ElideMiddle
                        color: picker.textColor
                        font.family: picker.nameFont.family
                        font.pixelSize: 14
                        font.weight: 600
                    }
                    TextField {
                        id: renameField

                        visible: picker.renaming
                        anchors.centerIn: parent
                        width: Math.min(parent.width, 420)
                        height: 28
                        leftPadding: 12
                        rightPadding: 12
                        topPadding: 0
                        bottomPadding: 0
                        horizontalAlignment: Text.AlignHCenter
                        color: picker.textColor
                        font.family: picker.nameFont.family
                        font.pixelSize: 13
                        background: Rectangle {
                            radius: 14
                            color: picker.chipColor
                            border.width: 1
                            border.color: picker.accentColor
                        }
                        Keys.onReturnPressed: picker.rename(text)
                        Keys.onEscapePressed: {
                            picker.renaming = false
                            keys.forceActiveFocus()
                        }
                        onActiveFocusChanged: if (!activeFocus && picker.renaming) picker.renaming = false
                    }
                }

                Item {
                    id: viewArea

                    x: picker.padding
                    y: titleRow.y + titleRow.height + 10
                    width: parent.width - 2 * picker.padding
                    height: card.viewHeight
                    visible: !overlay.sliced

                    // The grid: as many cards as fit a row, wide enough to fill it
                    GridView {
                        id: cards

                        readonly property int columns: Math.max(1, Math.floor(width / (picker.cardWidth + picker.cardSpacing)))

                        anchors.fill: parent
                        visible: picker.layout === "grid"
                        clip: true
                        cellWidth: Math.floor(width / columns)
                        cellHeight: Math.round((cellWidth - picker.cardSpacing) * 9 / 16) + 26 + picker.cardSpacing
                        boundsBehavior: Flickable.StopAtBounds
                        highlightFollowsCurrentItem: false
                        cacheBuffer: 400
                        model: picker.layout === "grid" ? rows : null
                        ScrollBar.vertical: ScrollBar {}
                        // Wallhaven's next page when scrolled to the end
                        onAtYEndChanged: if (atYEnd && picker.view === "wallhaven" && count > 0) picker.searchHaven(false)

                        delegate: Item {
                            id: cell

                            required property int index
                            required property string title
                            required property string key

                            width: cards.cellWidth
                            height: cards.cellHeight

                            Tile {
                                picker: overlay.host
                                x: picker.cardSpacing / 2
                                y: picker.cardSpacing / 2
                                width: cell.width - picker.cardSpacing
                                height: Math.round(width * 9 / 16)
                                item: picker.shown[cell.index] ?? null
                                isPicked: cell.GridView.isCurrentItem
                            }
                            Text {
                                x: picker.cardSpacing / 2
                                y: picker.cardSpacing / 2 + Math.round((cell.width - picker.cardSpacing) * 9 / 16) + 6
                                width: cell.width - picker.cardSpacing
                                text: cell.title
                                elide: Text.ElideMiddle
                                color: cell.GridView.isCurrentItem || cell.key === picker.appliedKey ? picker.textColor : picker.secondaryColor
                                font.family: picker.nameFont.family
                                font.pixelSize: 12
                                font.weight: cell.GridView.isCurrentItem ? 600 : 400
                            }
                        }
                    }

                    // The wall and the honeycomb, a row at a time
                    ListView {
                        id: tiles

                        anchors.fill: parent
                        visible: picker.layout === "wall" || picker.layout === "hex"
                        clip: true
                        bottomMargin: picker.layout === "hex" ? Math.round(picker.hexWidth * 1.1547 * 0.25) : 0
                        boundsBehavior: Flickable.StopAtBounds
                        cacheBuffer: 400
                        model: picker.rowModel
                        ScrollBar.vertical: ScrollBar {}
                        onAtYEndChanged: if (atYEnd && picker.view === "wallhaven" && count > 0) picker.searchHaven(false)

                        delegate: Item {
                            id: tileRow

                            required property var modelData

                            width: tiles.width
                            height: modelData.height

                            Repeater {
                                model: tileRow.modelData.items

                                delegate: Tile {
                                    required property var modelData

                                    picker: overlay.host
                                    x: modelData.x
                                    width: modelData.w
                                    height: modelData.h
                                    hex: picker.layout === "hex"
                                    item: picker.shown[modelData.i] ?? null
                                    isPicked: modelData.i === picker.pickedIndex
                                }
                            }
                        }
                    }

                    EmptyNote {
                        anchors.centerIn: parent
                    }
                }

                // Search and filters, then the colours
                Item {
                    id: filterRow

                    x: picker.padding
                    y: overlay.compact ? 10 : viewArea.visible ? viewArea.y + viewArea.height + 12 : titleRow.y + titleRow.height + 10
                    width: viewArea.width
                    height: 30

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Rectangle {
                            width: 190
                            height: 30
                            radius: 15
                            color: picker.chipColor

                            Text {
                                id: searchGlyph

                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: picker.view === "wallhaven" ? "travel_explore" : "search"
                                color: picker.secondaryColor
                                font.family: picker.iconFont.family
                                font.pixelSize: 17
                            }
                            TextField {
                                id: search

                                anchors.left: searchGlyph.right
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 6
                                rightPadding: 10
                                topPadding: 0
                                bottomPadding: 0
                                background: null
                                placeholderText: picker.view === "wallhaven" ? qsTr("Wallhaven, Enter searches") : qsTr("Search")
                                placeholderTextColor: picker.secondaryColor
                                color: picker.textColor
                                font.family: picker.nameFont.family
                                font.pixelSize: 12
                                onTextEdited: {
                                    if (picker.view === "wallhaven")
                                        return
                                    picker.query = text
                                    picker.moved = true
                                }
                                Keys.onReturnPressed: {
                                    if (picker.view === "wallhaven") {
                                        picker.havenQuery = text
                                        picker.searchHaven(true)
                                    }
                                    keys.forceActiveFocus()
                                }
                                Keys.onEscapePressed: keys.forceActiveFocus()
                            }
                        }

                        Chip {
                            visible: picker.view === "library"
                            text: qsTr("All")
                            on: picker.filter === "all"
                            onClicked: picker.filter = "all"
                        }
                        Chip {
                            visible: picker.view === "library"
                            glyph: "star"
                            tip: qsTr("Favourites")
                            on: picker.filter === "favorites"
                            onClicked: picker.filter = "favorites"
                        }
                        Chip {
                            visible: picker.view === "library" && picker.engineMode
                            text: qsTr("Engine")
                            tip: qsTr("Wallpaper Engine's wallpapers")
                            on: picker.filter === "engine"
                            onClicked: picker.filter = "engine"
                        }
                        Chip {
                            visible: picker.view === "library" && picker.engineMode
                            text: qsTr("Local")
                            tip: qsTr("Your picture files, with the ones saved from Wallhaven")
                            on: picker.filter === "local"
                            onClicked: picker.filter = "local"
                        }
                        Repeater {
                            model: picker.view === "library" && !picker.engineMode && picker.groups.length > 1 ? picker.groups : []

                            delegate: Chip {
                                required property string modelData

                                text: modelData
                                on: picker.filter === modelData
                                onClicked: picker.filter = modelData
                            }
                        }

                        // Wallhaven's filters, with the rest of the panel: the categories as one segmented control, then
                        // chips that cycle through their choices
                        Rectangle {
                            visible: picker.view === "wallhaven" && !overlay.compact
                            width: categoryRow.implicitWidth + 4
                            height: 30
                            radius: 15
                            color: picker.chipColor

                            Row {
                                id: categoryRow

                                anchors.centerIn: parent

                                Repeater {
                                    model: [qsTr("General"), qsTr("Anime"), qsTr("People")]

                                    delegate: Chip {
                                        required property string modelData
                                        required property int index

                                        implicitHeight: 26
                                        color: on ? picker.accentColor : "transparent"
                                        text: modelData
                                        on: picker.havenCategories[index] === "1"
                                        onClicked: {
                                            const next = picker.havenCategories.split("")
                                            next[index] = on ? "0" : "1"
                                            // One stays on: none would find nothing
                                            if (next.includes("1"))
                                                picker.setHavenFilter("havenCategories", next.join(""))
                                        }
                                    }
                                }
                            }
                        }
                        Chip {
                            visible: picker.view === "wallhaven" && !overlay.compact
                            glyph: "sort"
                            text: picker.havenSortings.find(s => s.id === picker.havenSorting)?.name ?? ""
                            tip: qsTr("The order")
                            onClicked: {
                                const i = picker.havenSortings.findIndex(s => s.id === picker.havenSorting)
                                picker.setHavenFilter("havenSorting", picker.havenSortings[(i + 1) % picker.havenSortings.length].id)
                            }
                        }
                        Chip {
                            visible: picker.view === "wallhaven" && !overlay.compact && picker.havenSorting === "toplist"
                            glyph: "date_range"
                            text: picker.havenRange
                            tip: qsTr("Top of the last…")
                            onClicked: picker.setHavenFilter("havenRange",
                                picker.havenRanges[(picker.havenRanges.indexOf(picker.havenRange) + 1) % picker.havenRanges.length])
                        }
                        Chip {
                            visible: picker.view === "wallhaven" && !overlay.compact
                            glyph: "aspect_ratio"
                            text: picker.havenRatios.find(r => r.id === picker.havenRatio)?.name ?? ""
                            tip: qsTr("The shape")
                            onClicked: {
                                const i = picker.havenRatios.findIndex(r => r.id === picker.havenRatio)
                                picker.setHavenFilter("havenRatio", picker.havenRatios[(i + 1) % picker.havenRatios.length].id)
                            }
                        }
                        Chip {
                            visible: picker.view === "wallhaven" && !overlay.compact
                            glyph: "hd"
                            text: picker.havenMinimums.find(m => m.id === picker.havenMinimum)?.name ?? ""
                            tip: qsTr("The smallest size")
                            onClicked: {
                                const i = picker.havenMinimums.findIndex(m => m.id === picker.havenMinimum)
                                picker.setHavenFilter("havenMinimum", picker.havenMinimums[(i + 1) % picker.havenMinimums.length].id)
                            }
                        }
                    }

                    // A dot for each main colour; the picked one ringed
                    Row {
                        visible: !overlay.compact
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Repeater {
                            model: picker.colours

                            delegate: Rectangle {
                                id: dot

                                required property var modelData
                                readonly property bool on: picker.colourFilter === modelData.id

                                width: 22
                                height: 22
                                radius: 11
                                color: "transparent"
                                border.width: on ? 2 : 0
                                border.color: picker.textColor
                                ToolTip.visible: dotHover.hovered
                                ToolTip.text: modelData.id
                                ToolTip.delay: 500

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: dot.on || dotHover.hovered ? 16 : 14
                                    height: width
                                    radius: width / 2
                                    color: dot.modelData.swatch
                                    border.width: 1
                                    border.color: Qt.alpha(picker.textColor, 0.25)
                                }
                                HoverHandler {
                                    id: dotHover

                                    cursorShape: Qt.PointingHandCursor
                                }
                                TapHandler {
                                    onTapped: picker.pickColour(dot.modelData.id)
                                }
                            }
                        }
                    }
                }

                // The layout, where it goes and how, then actions; when compact, only the actions, beside the filters
                Item {
                    x: picker.padding
                    y: overlay.compact ? filterRow.y : filterRow.y + filterRow.height + 10
                    width: viewArea.width
                    height: 30

                    Row {
                        visible: !overlay.compact
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        // The layouts, as one segmented control
                        Rectangle {
                            width: layoutRow.implicitWidth + 4
                            height: 30
                            radius: 15
                            color: picker.chipColor

                            Row {
                                id: layoutRow

                                anchors.centerIn: parent

                                Repeater {
                                    model: picker.layouts

                                    delegate: Chip {
                                        required property var modelData

                                        implicitHeight: 26
                                        implicitWidth: 34
                                        color: on ? picker.accentColor : "transparent"
                                        glyph: modelData.glyph
                                        tip: modelData.name
                                        on: picker.layout === modelData.id
                                        onClicked: ThemeSettings.set("wallpaperLayout", modelData.id)
                                    }
                                }
                            }
                        }
                        Chip {
                            visible: picker.screenCount > 1
                            glyph: picker.target === "all" ? "desktop_windows" : "monitor"
                            text: picker.target === "all" ? qsTr("All screens") : qsTr("Screen %1").arg(picker.targetIndex + 1)
                                + (picker.targetIndex === picker.monitor ? qsTr(" (this one)") : "")
                            tip: qsTr("Where it goes: a click picks the next screen")
                            // All screens, then each screen in turn
                            onClicked: {
                                picker.target = picker.target === "all" ? "0"
                                    : picker.targetIndex + 1 < picker.screenCount ? String(picker.targetIndex + 1) : "all"
                                picker.save()
                            }
                        }
                        // Cycles through YASB's transitions; only pictures set on every screen have one
                        Chip {
                            visible: picker.picked?.kind !== "engine" && (picker.target === "all" || picker.screenCount < 2)
                            glyph: "animation"
                            text: picker.transitions.find(t => t.id === ThemeSettings.wallpaperTransition)?.name ?? ""
                            tip: qsTr("The transition before a picture is set")
                            onClicked: {
                                const i = picker.transitions.findIndex(t => t.id === ThemeSettings.wallpaperTransition)
                                ThemeSettings.set("wallpaperTransition", picker.transitions[(i + 1) % picker.transitions.length].id)
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        // The colours, the layouts, the screens and the transition
                        Chip {
                            visible: overlay.sliced
                            glyph: overlay.compact ? "tune" : "expand_more"
                            tip: overlay.compact ? qsTr("More") : qsTr("Less")
                            on: !overlay.compact
                            onClicked: overlay.expanded = !overlay.expanded
                        }
                        Chip {
                            visible: picker.view === "library" && picker.picked?.kind === "picture"
                            glyph: "edit"
                            tip: qsTr("Rename (F2)")
                            onClicked: picker.startRename()
                        }
                        Chip {
                            visible: picker.view === "library" && picker.picked?.kind === "picture"
                            glyph: "delete"
                            text: picker.confirmDelete === picker.pickedKey && picker.pickedKey !== "" ? qsTr("Delete?") : ""
                            tip: qsTr("Move to the Recycle Bin (Delete)")
                            on: picker.confirmDelete === picker.pickedKey && picker.pickedKey !== ""
                            onClicked: picker.remove()
                        }
                        Chip {
                            glyph: "public"
                            tip: picker.view === "wallhaven" ? qsTr("Back to your wallpapers") : qsTr("Wallhaven")
                            on: picker.view === "wallhaven"
                            onClicked: picker.showView(picker.view === "wallhaven" ? "library" : "wallhaven")
                        }
                        Chip {
                            visible: picker.view === "wallhaven"
                            glyph: picker.picked && picker.savedFile(picker.pickedKey) !== "" ? "download_done" : "download"
                            tip: qsTr("Save with your wallpapers, without setting it")
                            enabled: !downloader.running
                            opacity: enabled ? 1 : 0.5
                            onClicked: picker.download(picker.picked, false)
                        }
                        Chip {
                            glyph: "shuffle"
                            tip: qsTr("A random one, from the favourites when there are any")
                            onClicked: picker.shuffle()
                        }
                        // Cycles through the shuffle timer's choices
                        Chip {
                            glyph: "timer"
                            text: picker.shuffleMinutes > 0 ? qsTr("%1 min").arg(picker.shuffleMinutes) : ""
                            tip: qsTr("Shuffle on a timer")
                            on: picker.shuffleMinutes > 0
                            onClicked: {
                                const i = picker.shuffleChoices.indexOf(picker.shuffleMinutes)
                                picker.shuffleMinutes = picker.shuffleChoices[(i + 1) % picker.shuffleChoices.length]
                                picker.save()
                            }
                        }
                        Chip {
                            glyph: "check"
                            text: qsTr("Set")
                            tip: qsTr("Set it (Enter)")
                            on: true
                            visible: picker.picked !== null
                            onClicked: picker.apply(picker.picked)
                        }
                    }
                }
            }
        }
    }
}
