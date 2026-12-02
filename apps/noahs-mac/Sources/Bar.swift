// The Lilac Moon bar (SketchyBar, home/.config/sketchybar) draws the moon this app computes:
// each time the moon changes, the bar gets a `noah_moon` event with its state and color, so the
// color rules stay here, in RoomIcon, and nowhere else. The bar reaches back through
// noahsmac:// links (Info.plist in build.sh): `menu` opens this app's menu at the pointer,
// `portal` opens the portal, `moon` sends the moon again (the bar asks when it starts).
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
    guard let sketchybar else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: sketchybar)
    process.arguments = ["--trigger", "noah_moon"] + moonVariables(moon, airDrop: airDrop)
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    // The bar not running is fine: it asks for the moon again when it starts.
    try? process.run()
  }
}
