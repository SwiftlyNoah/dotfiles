// The Lilac Moon bar (SketchyBar, home/.config/sketchybar) draws this app: its moon, and its menu
// in the bar's own style (MenuExport.swift), so the app's own menu bar item stays hidden while
// the bar runs (BarGuard.swift watches it and shows the item while it's down). The moon:
// each time the moon changes, the bar gets a `noah_moon` event with its state and color, so the
// color rules stay here, in RoomIcon, and nowhere else. The bar reaches back through
// noahsmac:// links (Info.plist in build.sh): `moon` sends the moon and the menu again (the bar
// asks when it starts, which also tells the guard it's back), `menu` opens the native menu at
// the pointer, and every menu action has a
// link of its own (App.swift).
import AppKit

enum Bar {
  /// SketchyBar as home-manager installs it; nil on a Mac or account without the bar.
  static let sketchybar: String? = {
    let path = "/etc/profiles/per-user/\(NSUserName())/bin/sketchybar"
    return FileManager.default.isExecutableFile(atPath: path) ? path : nil
  }()

  /// The event's variables: STATE is plain, tinted, wind_down or airdrop; COLOR is "#rrggbb"
  /// for tinted and empty otherwise.
  static func moonVariables(_ moon: RoomIcon, airDrop: Bool) -> [String] {
    if airDrop { return ["STATE=airdrop", "COLOR="] }
    switch moon {
    case .plain: return ["STATE=plain", "COLOR="]
    case .tinted(let hex): return ["STATE=tinted", "COLOR=\(hex)"]
    case .windDown: return ["STATE=wind_down", "COLOR="]
    }
  }

  static func publish(_ moon: RoomIcon, airDrop: Bool) {
    trigger("noah_moon", moonVariables(moon, airDrop: airDrop))
  }

  /// Sends the bar an event, fire and forget. The bar not running is fine: it asks again when
  /// it starts.
  static func trigger(_ event: String, _ variables: [String] = []) {
    guard let sketchybar else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: sketchybar)
    process.arguments = ["--trigger", event] + variables
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }
}
