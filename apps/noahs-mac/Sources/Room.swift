// The room: what noah-os's room service says right now (RoomNow), and the Room part of the menu
// built from it. Everything here is plain data and words, so the tests (test.sh) can check it
// without AppKit. The menu never shows the Halo; the room service handles it on its own. The
// keyboard's backlight has a submenu of its own.
import Foundation

/// RoomNow, as `noah room status --json` and each line of `noah room watch` print it. Only the
/// fields the menu uses; the rest (presence, the day so far, sources) is ignored.
struct RoomNow: Decodable, Equatable, Sendable {
  var version: Int?
  var lights: [Light]?
  var sensor: Sensor?
  var mode: Mode?
  var paused: Paused?
  var desk: Desk?
  var visit: Visit?
  var scene: SceneNow?
  var next: Next?
  var notices: [Notice]?
  /// The wake-up lights for every morning (noah-os contract v1.4); nil from an older room service.
  var wakeLights: WakeLights?

  struct WakeLights: Decodable, Equatable, Sendable {
    var on: Bool?
    /// The first morning they come back (YYYY-MM-DD), when off until a day.
    var until: String?
  }

  /// The wake-up time (noah-os room-fixture/4); nil from an older room service.
  var wakeTime: WakeTime?

  struct WakeTime: Decodable, Equatable, Sendable {
    /// The next morning's wake time, "HH:MM", or nil when the sleep schedule has none.
    var at: String?
    /// That morning (YYYY-MM-DD).
    var morning: String?
    /// "sleep_schedule", "every_morning" or "tomorrow_only".
    var source: String?
    /// The time set for every morning, "HH:MM", if any.
    var everyMorning: String?
    /// The time set for the next morning only, if any.
    var tomorrowOnly: Once?
    /// The sleep schedule's own wake time, "HH:MM", if it has one.
    var sleepSchedule: String?

    struct Once: Decodable, Equatable, Sendable {
      var day: String?
      var at: String?
    }
  }

  /// The keyboard's backlight (noah-os room-fixture/5); nil from an older room service.
  var keyboard: Keyboard?

  struct Keyboard: Decodable, Equatable, Sendable {
    /// "ok", "not_set_up", "disconnected" or "failed".
    var state: String?
    var connected: Bool?
    /// The mode showing, or nil when the keyboard shows an effect that isn't one of them.
    var mode: String?
    var on: Bool?
    /// Percent, 0 to 100.
    var brightness: Int?
    /// q1-light's modes in its own order: the menu lists these, never a list of its own.
    var modes: [ModeInfo]?

    struct ModeInfo: Decodable, Equatable, Sendable {
      var name: String
      var about: String?
    }
  }

  struct Light: Decodable, Equatable, Sendable {
    var key: String?
    var label: String?
    var on: Bool?
    var reachable: Bool?
    var colormode: String?
    var xy: [Double]?
    var ct: Int?
    var kelvin: Int?
    var colorName: String?
  }

  struct Sensor: Decodable, Equatable, Sendable {
    var tempF: Double?
  }

  struct Mode: Decodable, Equatable, Sendable {
    var current: String?
  }

  struct Desk: Decodable, Equatable, Sendable {
    var atDesk: Bool?
  }

  struct Visit: Decodable, Equatable, Sendable {
    var inRoom: Bool?
  }

  struct SceneNow: Decodable, Equatable, Sendable {
    var last: String?
  }

  struct Next: Decodable, Equatable, Sendable {
    var events: [Event]?
    struct Event: Decodable, Equatable, Sendable {
      var kind: String
      var at: String?
      var state: String?
    }
  }

  struct Notice: Decodable, Equatable, Sendable {
    var key: String?
    var text: String?

    /// `halo_service_down` and any other notice about the Halo, which the menu never shows.
    var aboutHalo: Bool {
      (key ?? "").localizedCaseInsensitiveContains("halo") || (text ?? "").localizedCaseInsensitiveContains("halo")
    }
  }

  static func decode(_ data: Data) -> RoomNow? {
    try? Room.decoder.decode(RoomNow.self, from: data)
  }
}

/// A pause of the automations (`paused` in RoomNow, and what `noah room pause` answers).
struct Paused: Decodable, Equatable, Sendable {
  var until: String?
  var untilMode: String?
  var level: Int?
  var by: String?
  var why: String?
}

/// What a scene run answers (SceneResult). Per light: ok, unreachable or failed. The Halo's own
/// field is left out on purpose: it never makes a run fail and the menu never shows it.
struct SceneResult: Decodable, Equatable, Sendable {
  var ok: Bool
  var scene: String?
  var lights: [String: String]?
}

/// One of the room's named scenes (contract 2.4). The menu lists the ones `noah room export
/// --public` names, with their colors (RoomScenes); until it answers, the fixed list below.
struct RoomScene: Equatable, Sendable {
  let key: String
  let name: String
  let family: String
}

enum Room {
  static let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.keyDecodingStrategy = .convertFromSnakeCase
    return d
  }()

  static let scenes: [RoomScene] = [
    .init(key: "arrive", name: "Arrive", family: "everyday"),
    .init(key: "arrive-late", name: "Arrive late", family: "everyday"),
    .init(key: "focus", name: "Focus", family: "everyday"),
    .init(key: "evening", name: "Evening", family: "everyday"),
    .init(key: "bright", name: "Bright", family: "everyday"),
    .init(key: "call", name: "Call", family: "moods"),
    .init(key: "watch", name: "Watch", family: "moods"),
    .init(key: "lilac-moon", name: "Lilac Moon", family: "moods"),
    .init(key: "wind-down", name: "Wind down", family: "sleep"),
    .init(key: "last-call", name: "Last call", family: "sleep"),
    .init(key: "lights-out", name: "Lights out", family: "sleep"),
    .init(key: "night-path", name: "Night path", family: "sleep"),
    .init(key: "wake", name: "Wake", family: "sleep"),
    .init(key: "away", name: "Away", family: "system"),
  ]

  /// The families in the order the menu lists them. A family the export names that isn't here
  /// (a newer room service's fun scenes, Party among them) goes after the moods, before sleep;
  /// `system` (Away) is never listed, since Room off is its item.
  static let familyOrder = ["everyday", "moods", "sleep"]

  /// The scenes the menu lists, in families: the export's (its names, its order inside each
  /// family), or the fixed list until the export has answered.
  static func listed(_ exported: [RoomScene]?) -> [[RoomScene]] {
    let source = exported.flatMap { $0.isEmpty ? nil : $0 } ?? scenes
    let all = source.filter { $0.family != "system" }
    var families: [String] = []
    for s in all where !families.contains(s.family) { families.append(s.family) }
    let others = families.filter { !familyOrder.contains($0) }
    let order = ["everyday", "moods"] + others + ["sleep"]
    return order.map { family in all.filter { $0.family == family } }.filter { !$0.isEmpty }
  }

  /// A scene's name: the fixed list's, else its key as words ("party" as "Party").
  static func sceneName(_ key: String, among exported: [RoomScene]? = nil) -> String {
    if let s = (exported ?? []).first(where: { $0.key == key }) ?? scenes.first(where: { $0.key == key }) { return s.name }
    let words = key.replacingOccurrences(of: "-", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
  }

  /// The four Hue lights' labels (contract 2.1), for when RoomNow doesn't carry them.
  static let lightLabels: [String: String] = [
    "bar-left": "Left bar", "bar-right": "Right bar", "fan-desk": "Fan, desk side", "fan-far": "Fan, far side",
  ]

  static let modeLabels: [String: String] = [
    "day": "Day", "evening": "Evening", "late": "Late", "wind_down": "Wind down", "sleep": "Sleep", "away": "Away",
  ]

  static let nextLabels: [String: String] = [
    "evening": "Evening", "late": "Late", "wind_down": "Wind down", "last_call": "Last call",
    "lights_out": "Lights out", "wake_ramp": "Wake ramp", "wake": "Wake",
  ]

  /// Lilac Moon's gold and base (palette.json): during wind down the moon is a base-colored
  /// crescent on a gold disk.
  static let amber = "#f6c177"
  static let night = "#1f1d30"

  // MARK: Times

  /// A calendar day, YYYY-MM-DD, as noon UTC; nil for one that isn't a day.
  static func day(_ text: String) -> Date? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd"
    f.isLenient = false
    guard text.count == 10, let d = f.date(from: text), f.string(from: d) == text else { return nil }
    return d.addingTimeInterval(12 * 3600)
  }

  /// "07:30" as minutes after midnight (450); nil for anything that isn't "HH:MM".
  static func minutes(_ hhmm: String) -> Int? {
    let parts = hhmm.split(separator: ":")
    guard hhmm.count == 5, parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m)
    else { return nil }
    return h * 60 + m
  }

  /// 450 minutes after midnight as "07:30".
  static func hhmm(_ minutes: Int) -> String {
    String(format: "%02d:%02d", minutes / 60, minutes % 60)
  }

  /// "07:30" as "7:30 am", the one way the menu writes a time (noah-os's own lines write it so
  /// too); nil for anything that isn't "HH:MM".
  static func clockWords(_ hhmm: String) -> String? {
    guard let total = minutes(hhmm) else { return nil }
    let h = total / 60, m = total % 60
    return "\((h + 11) % 12 + 1):\(String(format: "%02d", m)) \(h < 12 ? "am" : "pm")"
  }

  /// "Tue Dec 1" for a calendar day, YYYY-MM-DD; nil for one that isn't a day.
  static func shortDay(_ text: String) -> String? {
    guard let day = day(text) else { return nil }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "EEE MMM d"
    return f.string(from: day)
  }

  static func date(_ iso: String) -> Date? {
    if let d = try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return d }
    return try? Date(iso, strategy: .iso8601)
  }

  /// "9:40 pm", "7:40 am tomorrow" or "Sat 9:40 am", from where `now` is.
  static func clock(_ date: Date, now: Date, zone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = zone
    f.amSymbol = "am"
    f.pmSymbol = "pm"
    f.dateFormat = "h:mm a"
    let time = f.string(from: date)
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    switch days {
    case 0: return time
    case 1: return "\(time) tomorrow"
    default:
      f.dateFormat = "EEE"
      return "\(f.string(from: date)) \(time)"
    }
  }
}

// MARK: The feed's state

/// Where the menu's picture of the room comes from right now.
enum RoomState: Equatable, Sendable {
  case checking
  case live(RoomNow)
  /// `noah room` exited 4: the room service isn't running.
  case down
  /// There is no `noah room` to ask: noah-os isn't on this Mac, or it predates the room commands.
  case unavailable(String)
  /// The watch ended on its own; until status answers again, what it showed may be old.
  case reconnecting
  /// `noah room status` or `watch` failed some other way. The details go to the log, never the
  /// menu.
  case failed(RoomFailure)

  var now: RoomNow? {
    if case .live(let now) = self { return now }
    return nil
  }

  /// Whether `noah room` exists here (it answered, even if only to say the service is down), so
  /// the hotkeys and the scene colors are worth having.
  var cliExists: Bool {
    switch self {
    case .checking, .unavailable: false
    case .live, .down, .reconnecting, .failed: true
    }
  }
}

enum RoomFailure: Equatable, Sendable {
  case status
  case watch

  var sentence: String {
    switch self {
    case .status: "Couldn't read the room, trying again"
    case .watch: "Lost the room's live updates, trying again"
    }
  }
}

// MARK: The menu

enum RoomAction: Equatable, Sendable {
  case scene(String)
  case roomOff
  case leaving
  case bed
  case pause
  case resume
  /// The wake-up lights for every morning: on (true), or off until turned back on (false).
  case wakeLights(Bool)
  /// The wake-up time: "HH:MM" for every morning, or the next morning only with `tomorrow`; nil
  /// for the sleep schedule.
  case wakeTime(String?, tomorrow: Bool)
  /// The keyboard's backlight: one of q1-light's modes, until the next scene.
  case keyboardMode(String)
  /// The keyboard's brightness in percent, keeping its mode.
  case keyboardBrightness(Int)
  /// Asks for a wake-up time of any minute (a small time picker), for the next morning only or
  /// every morning (`tomorrow` is where the picker starts), then sets it as `wakeTime` does.
  case pickWakeTime(tomorrow: Bool)
  case openPage

  /// The `noah room` arguments for it (before `--json --client menubar`), or nil when it isn't a
  /// room command.
  var command: [String]? {
    switch self {
    case .scene(let key): ["scene", key]
    case .roomOff: ["scene", "away"]
    case .leaving: ["leaving"]
    case .bed: ["bed"]
    case .pause: ["pause", "--for", "1h"]
    case .resume: ["resume"]
    case .wakeLights(let on): ["wake", on ? "on" : "off"]
    case .wakeTime(let at?, let tomorrow): ["wake", "at", at] + (tomorrow ? ["--tomorrow"] : [])
    case .wakeTime(nil, _): ["wake", "at", "auto"]
    case .keyboardMode(let mode): ["keyboard", mode]
    case .keyboardBrightness(let percent): ["keyboard", "brightness", String(percent)]
    case .pickWakeTime, .openPage: nil
    }
  }
}

/// A global chord: ⌃⌥ plus a letter.
struct Hotkey: Equatable, Sendable {
  let letter: String // lowercase, as NSMenuItem's keyEquivalent wants it

  var glyphs: String { "⌃⌥\(letter.uppercased())" }
}

enum RoomEntry: Equatable, Sendable {
  case info(String)
  case item(Item)
  case submenu(String, [RoomEntry], subtitle: String? = nil)
  case separator

  struct Item: Equatable, Sendable {
    var title: String
    var subtitle: String?
    var action: RoomAction
    var enabled: Bool
    var checked = false
    var hotkey: Hotkey?
    /// The scene whose colors the item's dot shows, if any.
    var dot: String?
  }
}

struct RoomMenu: Equatable, Sendable {
  var header: String
  var entries: [RoomEntry]

  /// The scenes with a global chord, which sit at the top of the menu. Party's is taken only
  /// once the room service has the Party scene (`topScenes`).
  static let hotkeys: [String: Hotkey] = ["focus": Hotkey(letter: "f"), "watch": Hotkey(letter: "w"), "party": Hotkey(letter: "p")]

  /// Focus and Watch always; Party when the export lists it (an older room service has none).
  static func topScenes(_ exported: [RoomScene]?) -> [String] {
    ["focus", "watch"] + ((exported ?? []).contains { $0.key == "party" } ? ["party"] : [])
  }

  /// The Room part of the menu. `pageAvailable` is whether the portal has a link to open;
  /// `scenes` is the export's list of scenes (RoomScenes), nil until it has answered.
  static func build(_ state: RoomState, now: Date, zone: TimeZone = .current, pageAvailable: Bool,
                    scenes exported: [RoomScene]? = nil) -> RoomMenu {
    let room = state.now
    let live = room != nil
    var entries: [RoomEntry] = []

    entries.append(.info(stateLine(state, now: now, zone: zone)))
    for notice in room?.notices ?? [] where !notice.aboutHalo {
      if let text = notice.text, !text.isEmpty { entries.append(.info(text)) }
    }

    let current = room?.scene?.last
    // Focus, Watch and Party sit at the top with their hotkeys; every scene is in the submenu
    // with its colors (only there, so the main menu's titles keep their left edge), the fun ones
    // in a family of their own after the moods.
    func scene(_ key: String, top: Bool) -> RoomEntry.Item {
      .init(title: Room.sceneName(key, among: exported), action: .scene(key), enabled: live, checked: current == key,
            hotkey: top ? hotkeys[key] : nil, dot: top ? nil : key)
    }
    for key in topScenes(exported) { entries.append(.item(scene(key, top: true))) }
    var more: [RoomEntry] = []
    for family in Room.listed(exported) {
      if !more.isEmpty { more.append(.separator) }
      for s in family { more.append(.item(scene(s.key, top: false))) }
    }
    entries.append(.submenu("More scenes", more))
    // Room off is only the away scene, and the clock's automations carry on; Leaving is away mode
    // too, held until I'm back. Each is checked only for its own.
    let away = room?.mode?.current == "away"
    entries.append(.item(.init(title: "Room off", subtitle: "Automations stay on", action: .roomOff, enabled: live,
                               checked: current == "away" && !away)))
    // The keyboard's backlight: its modes and a few brightness steps, or a line when it's unplugged.
    // Nothing at all until it is set up, or from an older room service.
    if let keyboard = room?.keyboard, let entry = keyboardEntry(keyboard, enabled: live) {
      entries.append(entry)
    }

    entries.append(.separator)
    entries.append(.item(.init(title: "Leaving", subtitle: "Away until I'm back", action: .leaving, enabled: live, checked: away)))
    entries.append(.item(.init(title: "Going to bed", subtitle: "Lights out now", action: .bed, enabled: live)))
    if room?.paused != nil {
      entries.append(.item(.init(title: "Resume automations", action: .resume, enabled: live)))
    } else {
      entries.append(.item(.init(title: "Pause automations for an hour", action: .pause, enabled: live)))
    }
    // The wake-up lights, checked while on: a click turns them off for every morning (until clicked
    // again), or back on. Only from a room service that has the setting.
    if let wake = room?.wakeLights {
      let on = wake.on != false
      entries.append(.item(.init(title: "Wake-up lights", subtitle: on ? nil : wakeOffWords(wake), action: .wakeLights(!on),
                                 enabled: live, checked: on)))
    }
    // The wake-up time: where it comes from now, and a time for every morning or the next only.
    if let wake = room?.wakeTime {
      entries.append(wakeTimeMenu(wake, enabled: live))
    }

    entries.append(.separator)
    if let room, let next = nextLine(room, now: now, zone: zone) {
      entries.append(.info(next))
    }
    entries.append(.item(.init(title: "Open room page", action: .openPage, enabled: pageAvailable)))

    return RoomMenu(header: header(room), entries: entries)
  }

  /// The brightness steps the Keyboard submenu offers, in percent.
  static let keyboardSteps = [25, 50, 75, 100]

  /// "Keyboard" with its mode and brightness under it, and inside: the modes (the one showing
  /// checked), then the brightness steps. "Keyboard unplugged" alone when it isn't connected.
  static func keyboardEntry(_ k: RoomNow.Keyboard, enabled: Bool) -> RoomEntry? {
    switch k.state {
    case "disconnected": return .info("Keyboard unplugged")
    case "failed": return .info("Keyboard doesn't answer")
    case "ok": break
    default: return nil
    }
    let modes = k.modes ?? []
    guard !modes.isEmpty else { return nil }
    var inner: [RoomEntry] = modes.map { m in
      .item(.init(title: modeTitle(m.name), action: .keyboardMode(m.name), enabled: enabled, checked: k.mode == m.name))
    }
    inner.append(.separator)
    // A brightness changes nothing while the keyboard is off.
    let lit = k.mode != "off" && k.on != false
    for step in keyboardSteps {
      inner.append(.item(.init(title: "\(step)%", action: .keyboardBrightness(step), enabled: enabled && lit, checked: lit && k.brightness == step)))
    }
    return .submenu("Keyboard", inner, subtitle: keyboardWords(k))
  }

  /// "Press at 52%", "Off", or "Its own effect at 40%".
  static func keyboardWords(_ k: RoomNow.Keyboard) -> String {
    if k.mode == "off" || k.on == false { return "Off" }
    let name = k.mode.map(modeTitle) ?? "Its own effect"
    guard let b = k.brightness else { return name }
    return "\(name) at \(b)%"
  }

  /// A mode's name as a menu title: "press" as "Press".
  static func modeTitle(_ name: String) -> String {
    name.prefix(1).uppercased() + name.dropFirst()
  }

  /// "Off until Mon Nov 30" (back on that morning), or "Off every morning" until turned back on.
  static func wakeOffWords(_ wake: RoomNow.WakeLights) -> String {
    guard let day = wake.until.flatMap(Room.shortDay) else { return "Off every morning" }
    return "Off until \(day)"
  }

  /// The times a wake-up time list offers: every half hour for an hour either side of `center`
  /// ("HH:MM", 8:00 when there is none) rounded to the nearest half hour, kept inside the day.
  /// Five rows keep the bar's popup on a laptop's screen; any other minute is Pick a time's.
  static func wakeTimes(around center: String?) -> [String] {
    let middle = ((center.flatMap(Room.minutes) ?? 8 * 60) + 15) / 30 * 30
    let start = min(max(middle - 60, 0), 24 * 60 - 30 - 120)
    return stride(from: start, through: start + 120, by: 30).map(Room.hhmm)
  }

  /// The steps from the usual wake time that Tomorrow only offers, in minutes, with their words.
  static let tomorrowSteps: [(minutes: Int, words: String)] = [
    (-30, "Half an hour earlier"), (30, "Half an hour later"), (60, "An hour later"),
  ]

  /// The times offered for the next morning only: the usual time (every morning's, else the sleep
  /// schedule's) half an hour earlier, or half an hour or an hour later, each with those words
  /// under it, or 7, 8 and 9 am when there is no usual time. The one set is in the list.
  static func tomorrowTimes(_ wake: RoomNow.WakeTime) -> [(at: String, words: String?)] {
    var list: [(at: String, words: String?)]
    if let usual = (wake.everyMorning ?? wake.sleepSchedule).flatMap(Room.minutes) {
      list = tomorrowSteps.compactMap { step in
        let m = usual + step.minutes
        return (0..<24 * 60).contains(m) ? (Room.hhmm(m), step.words) : nil
      }
    } else {
      list = ["07:00", "08:00", "09:00"].map { ($0, nil) }
    }
    if let once = wake.tomorrowOnly?.at, Room.minutes(once) != nil, !list.contains(where: { $0.at == once }) {
      list.append((once, nil))
      list.sort { $0.at < $1.at }
    }
    return list
  }

  /// Where a time picker starts: the time set for that choice, else the next wake time, else 8:00.
  static func pickerStart(_ wake: RoomNow.WakeTime?, tomorrow: Bool) -> String {
    let set = tomorrow ? wake?.tomorrowOnly?.at : wake?.everyMorning
    return [set, wake?.at, wake?.sleepSchedule].compactMap { $0 }.first { Room.minutes($0) != nil } ?? "08:00"
  }

  /// "Wake-up time" with the next morning's time and its source under it, and inside: Use sleep
  /// schedule; then Tomorrow only, a few times near the usual one; then Every morning, a short
  /// list of times around the one set (else the next wake time); and Pick a time, for any minute
  /// either way. The times set are checked.
  static func wakeTimeMenu(_ wake: RoomNow.WakeTime, enabled: Bool) -> RoomEntry {
    func times(_ checked: String?, tomorrow: Bool) -> [RoomEntry] {
      var list = wakeTimes(around: checked ?? wake.at)
      // A time the list can't reach (11:50 pm) is in it anyway, checked.
      if let checked, Room.minutes(checked) != nil, !list.contains(checked) { list = (list + [checked]).sorted() }
      return list.map { at in
        .item(.init(title: Room.clockWords(at) ?? at, action: .wakeTime(at, tomorrow: tomorrow), enabled: enabled, checked: at == checked))
      }
    }
    let once = wake.tomorrowOnly?.at
    let auto = wake.everyMorning == nil && once == nil
    var inner: [RoomEntry] = [
      .item(.init(title: "Use sleep schedule", subtitle: wake.sleepSchedule.flatMap(Room.clockWords), action: .wakeTime(nil, tomorrow: false),
                  enabled: enabled, checked: auto)),
      .separator,
      .info(["Tomorrow only", wake.morning.flatMap(Room.shortDay)].compactMap { $0 }.joined(separator: " · ")),
    ]
    for t in tomorrowTimes(wake) {
      inner.append(.item(.init(title: Room.clockWords(t.at) ?? t.at, subtitle: t.words, action: .wakeTime(t.at, tomorrow: true),
                               enabled: enabled, checked: t.at == once)))
    }
    inner.append(.separator)
    inner.append(.submenu("Every morning", times(wake.everyMorning, tomorrow: false), subtitle: wake.everyMorning.flatMap(Room.clockWords)))
    inner.append(.item(.init(title: "Pick a time", action: .pickWakeTime(tomorrow: true), enabled: enabled)))
    return .submenu("Wake-up time", inner, subtitle: wakeTimeWords(wake))
  }

  /// "7:30 am every morning", "9:00 am tomorrow only" or "8:00 am from the sleep schedule".
  static func wakeTimeWords(_ wake: RoomNow.WakeTime) -> String {
    guard let at = wake.at.flatMap(Room.clockWords) else { return "No wake time in the sleep schedule" }
    switch wake.source {
    case "every_morning": return "\(at) every morning"
    case "tomorrow_only": return "\(at) tomorrow only"
    default: return "\(at) from the sleep schedule"
    }
  }

  /// "Room · Evening · 70.5°F"
  static func header(_ room: RoomNow?) -> String {
    var parts = ["Room"]
    if let mode = room?.mode?.current, let label = Room.modeLabels[mode] { parts.append(label) }
    if let f = room?.sensor?.tempF { parts.append(String(format: "%.1f°F", f)) }
    return parts.joined(separator: " · ")
  }

  static func stateLine(_ state: RoomState, now: Date, zone: TimeZone) -> String {
    switch state {
    case .checking: return "Checking"
    case .down: return "Room service isn't running"
    case .unavailable(let why): return why
    case .reconnecting: return "Reconnecting to the room service"
    case .failed(let failure): return failure.sentence
    case .live(let room):
      if let paused = room.paused { return pausedLine(paused, now: now, zone: zone) }
      if room.desk?.atDesk == true { return "Automations on · at the desk" }
      if room.visit?.inRoom == true { return "Automations on · in the room" }
      return "Automations on"
    }
  }

  /// "Paused until 9:40 pm, because I set the bars to rose", or "Paused by hand until 9:40 pm".
  static func pausedLine(_ p: Paused, now: Date, zone: TimeZone) -> String {
    var until = ""
    if let mode = p.untilMode, let label = Room.modeLabels[mode] {
      until = " until \(label)"
    } else if let at = p.until.flatMap(Room.date) {
      until = " until \(Room.clock(at, now: now, zone: zone))"
    }
    if p.by == "by_hand" { return "Paused by hand\(until)" }
    if let why = p.why, !why.isEmpty { return "Paused\(until), because \(why)" }
    return "Paused\(until)"
  }

  /// "Next: Wind down at 11:30 pm": the first planned boundary still ahead. The pause's own end
  /// is on the state line already, and a wake ramp that won't run isn't next.
  static func nextLine(_ room: RoomNow, now: Date, zone: TimeZone) -> String? {
    let upcoming = (room.next?.events ?? []).compactMap { e -> (String, Date)? in
      guard let label = Room.nextLabels[e.kind], let at = e.at.flatMap(Room.date), at > now else { return nil }
      if e.kind == "wake_ramp", let state = e.state, state != "planned" { return nil }
      return (label, at)
    }
    guard let first = upcoming.min(by: { $0.1 < $1.1 }) else { return nil }
    return "Next: \(first.0) at \(Room.clock(first.1, now: now, zone: zone))"
  }
}

// MARK: The moon icon

/// The menu bar moon: plain (template), the bars' color, or filled amber during wind down.
enum RoomIcon: Equatable, Sendable {
  case plain
  case tinted(String) // "#rrggbb"
  case windDown

  /// `lightMenuBar`: the menu bar is light, where a pale moon (cool white, warm white, gold, foam)
  /// would vanish, so those stay the plain template moon.
  static func of(_ state: RoomState, palette: [String: String], lightMenuBar: Bool = false) -> RoomIcon {
    guard let room = state.now else { return .plain }
    if room.mode?.current == "wind_down" { return .windDown }
    let bars = ["bar-left", "bar-right"].compactMap { key in room.lights?.first { $0.key == key } }
    for bar in bars where bar.on == true && bar.reachable != false {
      if let hex = Color.hex(of: bar, palette: palette) {
        return lightMenuBar && Color.luminance(hex) > 0.5 ? .plain : .tinted(hex)
      }
    }
    return .plain
  }
}

enum Color {
  /// A light's color as the screen shows it: the palette's hex for a named color, else from its
  /// xy or color temperature.
  static func hex(of light: RoomNow.Light, palette: [String: String]) -> String? {
    if let name = light.colorName, let hex = palette[name] { return hex }
    if light.colormode == "ct" {
      if let k = light.kelvin { return kelvin(k) }
      if let ct = light.ct, ct > 0 { return kelvin(Int(1_000_000 / Double(ct))) }
    }
    if let xy = light.xy, xy.count == 2 { return self.xy(xy[0], xy[1]) }
    return nil
  }

  /// Relative luminance (WCAG) of "#rrggbb", 0 for black to 1 for white.
  static func luminance(_ hex: String) -> Double {
    let value = Int(hex.dropFirst(), radix: 16) ?? 0
    let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF].map { c -> Double in
      let v = Double(c) / 255
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
  }

  /// CIE xy at full brightness to sRGB (Philips' wide gamut conversion).
  static func xy(_ x: Double, _ y: Double) -> String {
    guard y > 0 else { return "#ffffff" }
    let Y = 1.0, X = Y / y * x, Z = Y / y * (1 - x - y)
    var rgb = [
      X * 1.656492 - Y * 0.354851 - Z * 0.255038,
      -X * 0.707196 + Y * 1.655397 + Z * 0.036152,
      X * 0.051713 - Y * 0.121364 + Z * 1.011530,
    ].map { max(0, $0) }
    let top = rgb.max() ?? 1
    if top > 0 { rgb = rgb.map { $0 / top } }
    let gamma = rgb.map { v in v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
    return hex(gamma)
  }

  /// A color temperature in kelvin to sRGB (Tanner Helland's fit).
  static func kelvin(_ k: Int) -> String {
    let t = Double(min(max(k, 1000), 40000)) / 100
    let r = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
    let g = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492)
    let b = t >= 66 ? 255 : t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307
    return hex([r, g, b].map { $0 / 255 })
  }

  private static func hex(_ rgb: [Double]) -> String {
    "#" + rgb.map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
  }
}

// MARK: Scene colors

/// The scenes from `noah room export --public` (contract 8): each scene's name and family, in
/// the export's order, and its colors: the bars' (or the fan's when the bars are off), as the dot
/// beside it in the menu shows them. A scene the app can't read (a newer shape) is left out, not
/// the whole export.
struct RoomScenes: Equatable, Sendable {
  var palette: [String: String] = [:] // color name to "#rrggbb"
  var dots: [String: [String]] = [:] // scene key to one or two "#rrggbb"
  var scenes: [RoomScene] = []

  private struct Export: Decodable {
    var palette: [String: Swatch]
    var scenes: [Lenient<Scene>]
    struct Swatch: Decodable { var hex: String }
    struct Scene: Decodable {
      var key: String
      var name: String?
      var family: String?
      var lights: [String: Lenient<Light>]?
    }
    struct Light: Decodable {
      var on: Bool?
      var color: String?
      var kelvin: Int?
    }
  }

  /// A value that decodes to nil instead of failing what holds it.
  private struct Lenient<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
  }

  static func decode(_ data: Data) -> RoomScenes? {
    guard let export = try? JSONDecoder().decode(Export.self, from: data) else { return nil }
    var result = RoomScenes()
    result.palette = export.palette.mapValues { $0.hex.lowercased() }
    for scene in export.scenes.compactMap(\.value) {
      result.scenes.append(RoomScene(key: scene.key, name: scene.name ?? Room.sceneName(scene.key), family: scene.family ?? "other"))
      func hex(_ key: String) -> String? {
        guard let light = scene.lights?[key]?.value, light.on == true else { return nil }
        if let name = light.color { return result.palette[name] }
        return light.kelvin.map(Color.kelvin)
      }
      var colors = ["bar-left", "bar-right"].compactMap(hex)
      if colors.isEmpty { colors = ["fan-desk", "fan-far"].compactMap(hex) }
      if colors.count == 2, colors[0] == colors[1] { colors.removeLast() }
      result.dots[scene.key] = Array(colors.prefix(2))
    }
    return result
  }
}
