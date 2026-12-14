// The menu as rows: the Lilac Moon bar draws them in its own style, and the native menu
// (RoomMenuItems.swift) makes its Portal, AirDrop and Wallpaper items from the same rows, so the
// two say the same thing. Each time anything in it changes, this app writes the rows to menu.json
// (beside its other files in Application Support) and sends the bar `noah_menu`. Every row that
// does something carries the noahsmac:// link that does it (App.swift's handler), so the bar holds
// no logic of its own: it draws rows and opens links. Plain data and words, so the tests check it
// without AppKit.
//
// A row: kind (section, info, item, group, separator), text, subtitle, checked, enabled, link,
// dots (one or two "#rrggbb" for a scene), hotkey ("⌃⌥F"), and group, the id of the collapsed
// group it sits in, if any (a group row's own id is its `id`).
import Foundation

struct MenuRow: Encodable, Equatable {
  var kind: String
  var text: String = ""
  var subtitle: String?
  var checked = false
  var enabled = true
  var link: String?
  var dots: [String]?
  var hotkey: String?
  var id: String?
  var group: String?
  /// A picture drawn in place of the row's glyph: a PNG's path (the user switcher's accounts).
  var image: String?
}

/// One of the wallpaper's times of day (wallpaper/frames.py, through frames.json).
struct Frame: Decodable, Equatable, Sendable {
  let name: String
  let time: String // "17:45"
}

/// What the main display's wallpaper is: the dynamic one following the sun, one held frame, or
/// something else.
enum WallpaperChoice: Equatable { case sun, frame(Int), other }

enum MenuExport {
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/menu.json")

  /// The AirDrop minutes the menu offers, the only ones a noahsmac://airdrop link may ask for (0 is off).
  static let airDropMinutes = [0, 10, 30, 60]

  /// The rows for the Room part, groups flattened: a submenu becomes a group row and its items,
  /// marked with the group's id, which the bar shows when the group is opened.
  static func roomRows(_ menu: RoomMenu, dots: [String: [String]]?) -> [MenuRow] {
    var rows = [MenuRow(kind: "section", text: menu.header.isEmpty ? "Room" : menu.header)]
    var groups = 0
    func add(_ entries: [RoomEntry], group: String?) {
      for entry in entries {
        switch entry {
        case .info(let text):
          rows.append(MenuRow(kind: "info", text: text, group: group))
        case .separator:
          rows.append(MenuRow(kind: "separator", group: group))
        case .item(let item):
          rows.append(MenuRow(kind: "item", text: item.title, subtitle: item.subtitle, checked: item.checked,
                              enabled: item.enabled, link: item.action.link, dots: item.dot.flatMap { dots?[$0] },
                              hotkey: item.hotkey?.glyphs, group: group))
        case .submenu(let title, let inner, let subtitle):
          groups += 1
          let id = "room.\(groups)"
          rows.append(MenuRow(kind: "group", text: title, subtitle: subtitle, id: id, group: group))
          add(inner, group: id)
        }
      }
    }
    add(menu.entries, group: nil)
    return rows
  }

  /// What the Portal, AirDrop and Wallpaper parts show, as the app reads it.
  struct Others {
    var portal = PortalStatus()
    /// When AirDrop's open window ends, or nil while it's meant to be off.
    var airDropUntil: Date?
    /// Whether AirDrop's link is up right now.
    var airDropUp = false
    var wallpaper = WallpaperChoice.other
    var frames: [Frame] = []
  }

  /// The Portal section, then AirDrop and the wallpaper as groups that say what they're doing,
  /// as the room's Keyboard and Wake-up time do. Their choices open in place, so the popup stays
  /// shorter than a laptop's screen with any group open.
  static func otherRows(_ o: Others, now: Date, zone: TimeZone = .current) -> [MenuRow] {
    var rows = [MenuRow(kind: "section", text: "Portal"), MenuRow(kind: "info", text: o.portal.summary)]
    rows.append(MenuRow(kind: "item", text: "Open portal", enabled: o.portal.url != nil, link: "noahsmac://portal"))
    rows.append(MenuRow(kind: "item", text: "Copy link", enabled: o.portal.url != nil, link: "noahsmac://copy-link"))
    rows.append(MenuRow(kind: "separator"))

    func airDrop(_ text: String, _ minutes: Int) -> MenuRow {
      MenuRow(kind: "item", text: text, link: "noahsmac://airdrop?minutes=\(minutes)", group: "airdrop")
    }
    if let until = o.airDropUntil {
      rows.append(MenuRow(kind: "group", text: "AirDrop", subtitle: "On until \(Room.clock(until, now: now, zone: zone))", id: "airdrop"))
      rows.append(airDrop("Turn off", 0))
      rows.append(airDrop("Keep on for 30 minutes", 30))
    } else {
      rows.append(MenuRow(kind: "group", text: "AirDrop", subtitle: o.airDropUp ? "Turning off" : "Off, so calls stay smooth", id: "airdrop"))
      rows.append(airDrop("Turn on for 10 minutes", 10))
      rows.append(airDrop("Turn on for 30 minutes", 30))
      rows.append(airDrop("Turn on for an hour", 60))
    }

    var showing: String?
    if o.wallpaper == .sun { showing = "Following the sun" }
    if case .frame(let i) = o.wallpaper, o.frames.indices.contains(i) { showing = "Holding \(o.frames[i].name)" }
    rows.append(MenuRow(kind: "group", text: "Wallpaper", subtitle: showing, id: "wallpaper"))
    rows.append(MenuRow(kind: "item", text: "Follow the sun", checked: o.wallpaper == .sun, link: "noahsmac://wallpaper?frame=sun",
                        group: "wallpaper"))
    rows.append(MenuRow(kind: "separator", group: "wallpaper"))
    for (i, frame) in o.frames.enumerated() {
      rows.append(MenuRow(kind: "item", text: frame.name, subtitle: Room.clockWords(frame.time) ?? frame.time,
                          checked: o.wallpaper == .frame(i), link: "noahsmac://wallpaper?frame=\(i)", group: "wallpaper"))
    }
    return rows
  }

  static func encode(_ rows: [MenuRow]) -> Data? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try? encoder.encode(["rows": rows])
  }
}

/// menu.json, written only when the rows changed since the last write (kept in memory, so the
/// 3 s refresh never reads the file back), and the bar told each time.
@MainActor
final class MenuFile {
  let url: URL
  private let tell: () -> Void
  private var last: Data?
  private var failing = false

  init(url: URL = MenuExport.file, tell: @escaping () -> Void = { Bar.trigger("noah_menu") }) {
    self.url = url
    self.tell = tell
  }

  /// Writes the rows when they changed (and always when `force`), then tells the bar.
  func publish(_ rows: [MenuRow], force: Bool = false) {
    guard let data = MenuExport.encode(rows), force || data != last else { return }
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: .atomic)
    } catch {
      // Once per failure, not every 3 s.
      if !failing { logLine("menu: couldn't write \(url.path) (\(error.localizedDescription))") }
      failing = true
      return
    }
    failing = false
    last = data
    tell()
  }
}
