// The bar's look at the windows on screen, for Hammerspoon (home/.hammerspoon/init.lua,
// BarPrivacy): whether macOS shows its StatusIndicator (while anything captures the screen, camera
// or microphone) and whether the bar's band is up. Hammerspoon used to list every window itself
// every 2 seconds, which took 40 to 60 ms of its main thread each time, and its key and mouse taps
// waited behind it: a keystroke could stall that long. Here the list is read off the main thread
// every second and written to a small file (a line: captured, band, the time), which Hammerspoon
// reads instead; it lists the windows itself only when the file is stale (this app not running).
import CoreGraphics
import Foundation

final class BarLook: @unchecked Sendable {
  static let interval: TimeInterval = 1

  private let queue = DispatchQueue(label: "noahs-mac.bar-look", qos: .utility)
  private var timer: DispatchSourceTimer?
  private let file: URL
  private var last = ""
  private var written = Date.distantPast

  init(file: URL = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/bar-look"))
  {
    self.file = file
  }

  func start() {
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: Self.interval, leeway: .milliseconds(200))
    timer.setEventHandler { [weak self] in self?.look() }
    timer.resume()
    self.timer = timer
  }

  /// The windows on screen, as captured and band.
  static func read() -> (captured: Bool, band: Bool) {
    let width = CGDisplayBounds(CGMainDisplayID()).width
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
    else { return (false, true) }
    var captured = false
    var band = false
    for w in list {
      let owner = w[kCGWindowOwnerName as String] as? String ?? ""
      if owner == "Window Server", w[kCGWindowName as String] as? String == "StatusIndicator" { captured = true }
      if !band, owner.contains("sketchybar"),
         let b = w[kCGWindowBounds as String] as? [String: Any],
         let y = b["Y"] as? Double, let bw = b["Width"] as? Double,
         y == 0, bw >= width - 1
      {
        band = true
      }
    }
    return (captured, band)
  }

  /// The screens asleep or the session locked or switched away (as BarGuard's look): nothing to see.
  static func away() -> Bool {
    guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
          let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool == true || session["kCGSSessionOnConsoleKey"] as? Bool == false
  }

  private func look() {
    if Self.away() { return }
    let (captured, band) = Self.read()
    let state = "\(captured ? 1 : 0) \(band ? 1 : 0)"
    let now = Date()
    // Written on a change, and every few seconds so Hammerspoon can tell it is fresh.
    guard state != last || now.timeIntervalSince(written) >= 3 else { return }
    last = state
    written = now
    let line = "\(state) \(Int(now.timeIntervalSince1970))\n"
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? line.write(to: file, atomically: true, encoding: .utf8)
  }
}
