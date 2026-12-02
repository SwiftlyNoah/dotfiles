// The menu, for the Lilac Moon bar to draw in its own style. Each time anything in it changes,
// this app writes it as rows to menu.json (beside its other files in Application Support) and
// sends the bar `noah_menu`. Every row that does something carries the noahsmac:// link that does
// it (App.swift's handler), so the bar holds no logic of its own: it draws rows and opens links.
//
// A row: kind (section, info, item, group, separator), text, subtitle, checked, enabled, link,
// dots (one or two "#rrggbb" for a scene), hotkey ("⌃⌥F"), and group, the id of the collapsed
// group it sits in, if any (a group row's own id is its `id`).
import AppKit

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
}

enum MenuExport {
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/menu.json")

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
                              enabled: item.enabled, link: item.action.link,
                              dots: item.dot.flatMap { dots?[$0] }, hotkey: item.hotkey.map { "⌃⌥" + $0.letter.uppercased() },
                              group: group))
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

  @MainActor static func otherRows(portal: PortalStatus) -> [MenuRow] {
    var rows: [MenuRow] = [MenuRow(kind: "section", text: "Portal"), MenuRow(kind: "info", text: portal.summary)]
    rows.append(MenuRow(kind: "item", text: "Open Portal", enabled: portal.url != nil, link: "noahsmac://portal"))
    rows.append(MenuRow(kind: "item", text: "Copy Link", enabled: portal.url != nil, link: "noahsmac://copy-link"))

    rows.append(MenuRow(kind: "section", text: "AirDrop"))
    if let until = AirDrop.openUntil() {
      rows.append(MenuRow(kind: "info", text: "On until \(until.formatted(date: .omitted, time: .shortened))"))
      rows.append(MenuRow(kind: "item", text: "Turn Off", link: "noahsmac://airdrop?minutes=0"))
      rows.append(MenuRow(kind: "item", text: "Keep On for 30 Minutes", link: "noahsmac://airdrop?minutes=30"))
    } else {
      rows.append(MenuRow(kind: "info", text: AirDrop.isUp ? "Turning off" : "Off, so calls stay smooth"))
      for (title, minutes) in [("Turn On for 10 Minutes", 10), ("Turn On for 30 Minutes", 30), ("Turn On for an Hour", 60)] {
        rows.append(MenuRow(kind: "item", text: title, link: "noahsmac://airdrop?minutes=\(minutes)"))
      }
    }

    rows.append(MenuRow(kind: "section", text: "Wallpaper"))
    let current = Wallpaper.current()
    rows.append(MenuRow(kind: "item", text: "Follow the Sun", checked: current == .sun, link: "noahsmac://wallpaper?frame=sun"))
    var holding: String?
    if case .frame(let i) = current, Wallpaper.frames.indices.contains(i) { holding = Wallpaper.frames[i].name }
    rows.append(MenuRow(kind: "group", text: holding.map { "Holding \($0)" } ?? "Hold One Time of Day", id: "wallpaper"))
    for (i, frame) in Wallpaper.frames.enumerated() {
      rows.append(MenuRow(kind: "item", text: frame.name, subtitle: frame.clockTime, checked: current == .frame(i),
                          link: "noahsmac://wallpaper?frame=\(i)", group: "wallpaper"))
    }
    return rows
  }

  /// Writes the rows when they changed (and always when `force`), then tells the bar.
  @MainActor static func publish(_ rows: [MenuRow], force: Bool = false) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(["rows": rows]) else { return }
    if !force, (try? Data(contentsOf: file)) == data { return }
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
    Bar.trigger("noah_menu")
  }
}
