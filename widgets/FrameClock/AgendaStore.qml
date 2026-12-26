// From the amnweb.agenda addon (MIT, https://github.com/amnweb/yasb-addons), unchanged below
pragma Singleton

// Events and calendars shared by every bar, kept in the widget's DataFolder
import "../../layouts"
import QtQuick
import Yasb
import Yasb.Common
import "agenda.js" as Cal

QtObject {
    id: store

    readonly property ThemeDataFolder dataFolder: ThemeDataFolder { widget: "FrameClock" }
    readonly property TimeZones zones: TimeZones {}

    property int revision: 0
    readonly property string today: _today
    readonly property var calendars: _calendars
    readonly property bool syncing: _fetching !== ""
    readonly property string error: _error
    readonly property bool readFailed: _readFailed
    readonly property string readFailedMessage: qsTr("Nothing can be saved until the damaged data file is repaired")
    readonly property var next: _next
    readonly property int barLead: _barLead
    readonly property string barStyle: _barStyle

    property bool reminders: true
    property int allDayReminderHour: 9
    property int syncMinutes: 30
    property string timeFormat: "HH:mm"

    property string _today: Cal.dayKey(Date.now())
    property var _calendars: []
    property var _next: null
    property string _error: ""
    property var _local: []
    property var _localEvents: []
    property var _remote: ({})
    property var _reminded: ({})
    property var _queue: []
    property string _fetching: ""
    property bool _started: false
    property bool _readFailed: false
    property int _barLead: -1
    property string _barStyle: "time"

    readonly property Timer _saveTimer: Timer {
        interval: 400
        onTriggered: store._save()
    }

    readonly property Timer _clock: Timer {
        interval: 30000
        running: store._started
        repeat: true
        triggeredOnStart: true
        onTriggered: store._tick()
    }

    readonly property Timer _syncTimer: Timer {
        interval: Math.max(5, store.syncMinutes) * 60000
        running: store._started && store._calendars.length > 0
        repeat: true
        onTriggered: store.syncAll()
    }

    readonly property Timer _downloadTimeout: Timer {
        interval: 60000
        onTriggered: store._abortDownload()
    }
    property var _request: null

    readonly property Connections _quit: Connections {
        target: Qt.application
        function onAboutToQuit() {
            if (store._saveTimer.running)
                store._save()
        }
    }

    function start() {
        if (_started)
            return
        _local = _readList("events.json", "events")
        _calendars = _readList("calendars.json", "calendars")
        _readOptions()
        _localEvents = _local.map(_toEvent)
        for (const c of _calendars) {
            const cached = FileStore.read(dataFolder.file(`cache/${c.id}.ics`))
            if (cached !== "") {
                const parsed = Cal.parseIcs(cached, _ianaOffset)
                _remote[c.id] = parsed.events
            }
        }
        _started = true
        revision++
        const due = Date.now() - syncMinutes * 60000
        if (_calendars.some(c => (c.lastSync || 0) < due))
            syncAll()
    }

    function setBarLead(minutes: int) {
        _barLead = minutes
        _saveOptions()
    }

    function setBarStyle(style: string) {
        _barStyle = style
        _saveOptions()
    }

    function _saveOptions() {
        FileStore.write(dataFolder.file("options.json"),
            JSON.stringify({ version: 1, barLead: _barLead, barStyle: _barStyle }, null, 2))
    }

    function _readOptions() {
        try {
            const options = JSON.parse(FileStore.read(dataFolder.file("options.json")))
            if (Number.isInteger(options.barLead) && options.barLead >= 0)
                _barLead = options.barLead
            if (["dot", "title", "time"].includes(options.barStyle))
                _barStyle = options.barStyle
        } catch (e) {
        }
    }

    function event(uid: string): var {
        const e = _local.find(x => x.uid === uid)
        return e ? JSON.parse(JSON.stringify(e)) : null
    }

    // Times are minutes from midnight of date; endMinute past 1440 ends the next day
    function saveEvent(fields: var): string {
        if (_readFailed)
            return ""
        const uid = fields.uid || (Date.now().toString(36) + Math.random().toString(36).slice(2, 8))
        const old = _local.find(x => x.uid === uid)
        const e = {
            uid: uid,
            title: fields.title,
            location: fields.location || "",
            notes: fields.notes || "",
            allDay: !!fields.allDay,
            date: fields.date,
            startMinute: fields.allDay ? 0 : fields.startMinute,
            endMinute: fields.allDay ? 0 : fields.endMinute,
            days: fields.allDay ? Math.max(1, fields.days || 1) : 1,
            rule: old && Cal.repeatOf(old.rule) === fields.repeat ? old.rule : Cal.ruleFor(fields.repeat),
            exdates: old && Cal.repeatOf(old.rule) === fields.repeat ? old.exdates : [],
            remind: fields.remind ?? -1,
            color: fields.color || 0,
            created: old ? old.created : Date.now()
        }
        _local = old ? _local.map(x => x.uid === uid ? e : x) : _local.concat(e)
        _afterEdit()
        return uid
    }

    function removeEvent(uid: string) {
        _local = _local.filter(x => x.uid !== uid)
        _afterEdit()
    }

    function skipDay(uid: string, day: string) {
        _local = _local.map(x => x.uid === uid ? Object.assign({}, x, { exdates: (x.exdates || []).concat(day) }) : x)
        _afterEdit()
    }

    function occurrences(from: real, to: real): var {
        const out = []
        const add = (ev, source, color, remind) => {
            for (const start of Cal.occurrenceStarts(ev, from, to)) {
                out.push({
                    key: `${source}|${ev.uid}|${start}`, uid: ev.uid, source: source,
                    title: ev.title || qsTr("(No title)"), location: ev.location, notes: ev.notes, allDay: ev.allDay,
                    start: start, end: start + (ev.end - ev.start), color: color, remind: remind,
                    recurring: !!ev.rule, editable: source === ""
                })
            }
        }
        for (const ev of _localEvents)
            add(ev, "", ev.color, ev.remind)
        for (const c of _calendars) {
            if (c.visible === false)
                continue
            for (const ev of _remote[c.id] || [])
                add(ev, c.id, c.color, c.remind ?? -1)
        }
        return out.sort((a, b) => (b.allDay - a.allDay) || (a.start - b.start) || a.title.localeCompare(b.title))
    }

    function exportIcs(): string {
        const path = dataFolder.file("export/agenda.ics")
        const events = _localEvents.map(e => Object.assign({}, e))
        if (!FileStore.write(path, Cal.toIcs(events, qsTr("Agenda"))))
            return ""
        return FileStore.resolve(path)
    }

    function importFile(path: string): var {
        if (_readFailed)
            return { count: 0, error: readFailedMessage }
        const text = FileStore.read(path)
        if (text === "")
            return { count: 0, error: qsTr("%1 could not be read").arg(FileStore.resolve(path) || path) }
        const parsed = Cal.parseIcs(text, _ianaOffset)
        if (parsed.error !== "")
            return { count: 0, error: qsTr("This file holds no calendar") }
        const known = new Set(_local.map(e => e.uid))
        const added = []
        for (const ev of parsed.events) {
            const uid = `import-${ev.uid}`
            if (known.has(uid) || known.has(ev.uid))
                continue
            known.add(uid)
            added.push(Object.assign(Cal.toStored(ev), { uid: uid, remind: -1, color: 0, created: Date.now() }))
        }
        if (added.length > 0) {
            _local = _local.concat(added)
            _afterEdit()
        }
        return { count: added.length, error: "" }
    }

    function addCalendar(name: string, url: string, color: int) {
        if (_readFailed)
            return
        const id = Date.now().toString(36) + Math.random().toString(36).slice(2, 6)
        _calendars = _calendars.concat({ id: id, name: name.trim(), url: url.trim(), color: color, visible: true,
            remind: -1, lastSync: 0, count: 0, error: "" })
        _saveCalendars()
        sync(id)
    }

    function updateCalendar(id: string, changes: var) {
        _calendars = _calendars.map(c => c.id === id ? Object.assign({}, c, changes) : c)
        _saveCalendars()
        revision++
    }

    function removeCalendar(id: string) {
        _calendars = _calendars.filter(c => c.id !== id)
        delete _remote[id]
        _queue = _queue.filter(q => q !== id)
        FileStore.write(dataFolder.file(`cache/${id}.ics`), "")
        _saveCalendars()
        revision++
    }

    function syncAll() {
        for (const c of _calendars)
            sync(c.id)
    }

    function sync(id: string) {
        if (_fetching === id || _queue.includes(id))
            return
        _queue = _queue.concat(id)
        if (_fetching === "")
            _fetchNext()
    }

    function _readList(name: string, field: string): var {
        const raw = FileStore.read(dataFolder.file(name))
        // A file that is there but reads as nothing is damaged or locked: never write over it
        if (raw.trim() === "" && !FileStore.exists(dataFolder.file(name)))
            return []
        try {
            const list = JSON.parse(raw)[field]
            if (!Array.isArray(list))
                throw new Error(qsTr("it holds no list of %1").arg(field))
            return list
        } catch (e) {
            _readFailed = true
            _error = qsTr("%1 could not be read: %2").arg(FileStore.resolve(dataFolder.file(name))).arg(e.message)
            console.warn("Agenda:", _error)
            return []
        }
    }

    function _toEvent(e: var): var {
        const day = Cal.fromKey(e.date)
        const y = day.getFullYear()
        const m = day.getMonth()
        const d = day.getDate()
        const start = e.allDay ? day.getTime() : new Date(y, m, d, 0, e.startMinute).getTime()
        const end = e.allDay ? Cal.addDays(start, e.days || 1) : new Date(y, m, d, 0, e.endMinute).getTime()
        return { uid: e.uid, title: e.title, location: e.location, notes: e.notes, allDay: e.allDay, start: start,
            end: Math.max(start, end), rule: e.rule, exdates: e.exdates || [], remind: e.remind, color: e.color }
    }

    function _afterEdit() {
        _localEvents = _local.map(_toEvent)
        revision++
        _saveTimer.restart()
        _tick()
    }

    function _save() {
        _saveTimer.stop()
        if (_readFailed)
            return
        if (FileStore.write(dataFolder.file("events.json"), JSON.stringify({ version: 1, events: _local }, null, 2)))
            _error = ""
        else
            _error = qsTr("Your events could not be saved. YASB's log says why.")
    }

    function _saveCalendars() {
        if (!_readFailed)
            FileStore.write(dataFolder.file("calendars.json"), JSON.stringify({ version: 1, calendars: _calendars }, null, 2))
    }

    function _ianaOffset(tzid: string): var {
        const zone = tzid.replace(/^\/+/, "")
        if (!/^[A-Za-z_]+\/[A-Za-z_\-+\/0-9]+$/.test(zone) && !/^(UTC|GMT|Etc\/.+)$/.test(zone))
            return null
        const now = Date.now()
        const text = zones.format(zone, "yyyy-MM-dd HH:mm", "C")
        const m = /^(\d+)-(\d+)-(\d+) (\d+):(\d+)$/.exec(text)
        if (!m)
            return null
        const there = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])
        return Math.round((there - now) / 900000) * 15
    }

    function _resolveUrl(url: string): string {
        return url.replace(/%(\w+)%/g, (match, name) => Environment.value(name) || match).replace(/^webcal:\/\//i, "https://")
    }

    function _fetchNext() {
        while (_queue.length > 0) {
            const id = _queue[0]
            _queue = _queue.slice(1)
            const c = _calendars.find(x => x.id === id)
            if (!c)
                continue
            const url = _resolveUrl(c.url)
            _fetching = id
            if (/^https?:\/\//i.test(url)) {
                _download(url)
                return
            }
            const text = FileStore.read(url)
            _fetched(text, text === "" ? qsTr("%1 could not be read").arg(FileStore.resolve(url) || url) : "")
            return
        }
    }

    function _download(url: string) {
        const xhr = new XMLHttpRequest()
        _request = xhr
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || store._request !== xhr)
                return
            store._request = null
            store._downloadTimeout.stop()
            if (xhr.status >= 200 && xhr.status < 300)
                store._fetched(xhr.responseText, "")
            else
                store._fetched("", store._downloadError(xhr.status, url))
        }
        xhr.open("GET", url)
        xhr.send()
        _downloadTimeout.restart()
    }

    function _abortDownload() {
        const xhr = _request
        // Cleared first, so the aborted request's own answer is ignored
        _request = null
        xhr?.abort()
        _fetched("", qsTr("The calendar didn't answer within a minute. YASB tries again later."))
    }

    function _downloadError(status: int, url: string): string {
        const google = /calendar\.google\.com/i.test(url)
        if (status === 0)
            return qsTr("The calendar couldn't be reached. Check the link and your internet connection.")
        if (status === 404 || status === 410) {
            if (google && /\/public\//i.test(url))
                return qsTr("Google says this calendar isn't public (404). In Google Calendar, copy its \"Secret address in iCal format\" instead, or make the calendar public.")
            return qsTr("No calendar at this link (%1). Check that it's the iCal (.ics) link.").arg(status)
        }
        if (status === 401 || status === 403)
            return qsTr("The calendar refused access (%1). The link may have changed: copy it again from your calendar.").arg(status)
        return qsTr("The calendar's server answered with error %1. YASB tries again later.").arg(status)
    }

    function _fetched(text: string, failure: string) {
        const id = _fetching
        _fetching = ""
        const c = _calendars.find(x => x.id === id)
        if (c) {
            const changes = { lastSync: Date.now(), error: failure }
            if (failure === "") {
                const parsed = Cal.parseIcs(text, _ianaOffset)
                if (parsed.error !== "") {
                    changes.error = qsTr("The link gave no calendar: %1").arg(parsed.error)
                } else {
                    _remote[id] = parsed.events
                    changes.count = parsed.events.length
                    if (c.name === "")
                        changes.name = parsed.name || qsTr("Calendar")
                    FileStore.write(dataFolder.file(`cache/${id}.ics`), text)
                }
            }
            _calendars = _calendars.map(x => x.id === id ? Object.assign({}, x, changes) : x)
            _saveCalendars()
            revision++
            _tick()
        }
        _fetchNext()
    }

    function _timeText(time: real): string {
        return Qt.formatTime(new Date(time), timeFormat)
    }

    function _tick() {
        const now = Date.now()
        const day = Cal.dayKey(now)
        if (day !== _today) {
            _today = day
            revision++
        }
        const list = occurrences(now - 6 * 3600000, now + 2 * 86400000)
        const upcoming = list.find(o => !o.allDay && o.end > now && o.start > now - 600000) ?? null
        if ((upcoming?.key ?? "") !== (_next?.key ?? "") || (upcoming?.title ?? "") !== (_next?.title ?? ""))
            _next = upcoming
        if (!reminders)
            return
        for (const o of list) {
            if (o.remind < 0 || _reminded[o.key])
                continue
            const base = o.allDay ? o.start + allDayReminderHour * 3600000 : o.start
            const at = base - o.remind * 60000
            if (now < at || now > at + 600000 || now >= (o.allDay ? o.end : o.start + 60000))
                continue
            _reminded[o.key] = now
            const minutes = Math.round((base - now) / 60000)
            const when = o.allDay ? qsTr("All day")
                : minutes <= 0 ? qsTr("Now · %1").arg(_timeText(o.start))
                : qsTr("In %1 · %2 – %3").arg(minutes >= 60 ? qsTr("%1 h").arg(Math.round(minutes / 60))
                    : qsTr("%1 min").arg(minutes)).arg(_timeText(o.start)).arg(_timeText(o.end))
            Notifier.toast(o.title, o.location ? `${when}\n${o.location}` : when)
        }
        const old = now - 2 * 86400000
        for (const key in _reminded) {
            if (_reminded[key] < old)
                delete _reminded[key]
        }
    }
}
