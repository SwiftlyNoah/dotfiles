// The bar's look at the screen, for Hammerspoon (home/.hammerspoon/init.lua, BarPrivacy):
// whether something is capturing the screen, and whether the bar's band is up.
//
// Captured means the screen itself is being taken: a share in Zoom, Meet, Teams or FaceTime, a
// QuickTime or screencapture recording, any ScreenCaptureKit stream, or someone viewing this Mac
// through Screen Sharing. WindowServer answers that directly (CGSIsScreenWatcherPresent, true
// exactly while a capture stream runs; a single screenshot doesn't count). The microphone and
// camera don't: macOS's StatusIndicator window, which this used to look for, is up for those too
// (a call, dictation, Siri, System Settings' Sound pane), and private mode flickered on with them.
// screensharingd running counts as well, since launchd starts it only for a viewer.
//
// The watcher is asked 4 times a second, which costs next to nothing; the window list (for the
// band) once a second, off the main thread: listing the windows in Hammerspoon took 40 to 60 ms
// of its main thread, and its key and mouse taps waited behind it. The answer goes to a small
// file (a line: captured, band, the time) on every change and every 3 seconds, so Hammerspoon can
// tell it's fresh, and each change is also posted as a distributed notification, so Hammerspoon
// pushes private mode to the bar at once instead of at its next look.
import CoreGraphics
import Darwin
import Foundation

final class BarLook: @unchecked Sendable {
  static let interval: TimeInterval = 0.25
  static let bandInterval: TimeInterval = 1
  static let heartbeat: TimeInterval = 3
  static let notification = Notification.Name("com.noahbrauner.noahs-mac.bar-look")

  struct State: Equatable {
    var captured: Bool
    var band: Bool
    var line: String { "\(captured ? 1 : 0) \(band ? 1 : 0)" }
  }

  private let queue = DispatchQueue(label: "noahs-mac.bar-look", qos: .utility)
  private var timer: DispatchSourceTimer?
  private let file: URL
  private let captured: () -> Bool
  private let band: () -> Bool
  private let away: () -> Bool
  private let post: () -> Void
  private var last: State?
  private var written = Date.distantPast
  private var bandValue = true
  private var bandAt = Date.distantPast

  init(
    file: URL = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Application Support/Noah's Mac/bar-look"),
    captured: @escaping () -> Bool = BarLook.screenCaptured,
    band: @escaping () -> Bool = BarLook.bandUp,
    away: @escaping () -> Bool = BarLook.away,
    post: @escaping () -> Void = {
      DistributedNotificationCenter.default().postNotificationName(
        BarLook.notification, object: nil, userInfo: nil, deliverImmediately: true)
    }
  ) {
    self.file = file
    self.captured = captured
    self.band = band
    self.away = away
    self.post = post
  }

  func start() {
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: Self.interval, leeway: .milliseconds(50))
    timer.setEventHandler { [weak self] in self?.tick() }
    timer.resume()
    self.timer = timer
  }

  /// One look: the state written (and posted, when it changed) as needed. Returns what was written.
  @discardableResult
  func tick(now: Date = Date()) -> String? {
    if away() { return nil }
    if now.timeIntervalSince(bandAt) >= Self.bandInterval || now < bandAt {
      bandValue = band()
      bandAt = now
    }
    let state = State(captured: captured(), band: bandValue)
    let changed = state != last
    guard changed || now.timeIntervalSince(written) >= Self.heartbeat || now < written else { return nil }
    last = state
    written = now
    let line = "\(state.line) \(Int(now.timeIntervalSince1970))\n"
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? line.write(to: file, atomically: true, encoding: .utf8)
    if changed { post() }
    return line
  }

  // MARK: The real probes

  /// WindowServer's own answer to "is anything capturing the screen", from SkyLight. Looked up
  /// at run time, so a macOS without it still launches the app: then nil, and screenCaptured
  /// falls back to the StatusIndicator window.
  private static let watcherPresent: (@convention(c) () -> Bool)? = {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
          let symbol = dlsym(handle, "SLSIsScreenWatcherPresent") ?? dlsym(handle, "CGSIsScreenWatcherPresent")
    else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
  }()

  static func screenCaptured() -> Bool {
    if let watcherPresent { return watcherPresent() || screenSharingViewer() }
    return statusIndicator() || screenSharingViewer()
  }

  /// screensharingd runs only while someone views or controls this Mac (launchd starts it for a
  /// connection, and it leaves when the last one ends).
  static func screenSharingViewer() -> Bool { runningNames().contains(where: isScreenSharingDaemon) }

  static func isScreenSharingDaemon(_ name: String) -> Bool { name == "screensharingd" }

  /// Every process's short name, from the kernel's process table (as ps reads it), which lists
  /// root's daemons too; proc_name can't read those.
  static func runningNames() -> [String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    var size = 0
    guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
    size += size / 8
    var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
    guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }
    return procs.prefix(size / MemoryLayout<kinfo_proc>.stride).map { proc in
      withUnsafeBytes(of: proc.kp_proc.p_comm) { raw in
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
      }
    }
  }

  /// The old signal, kept only for a macOS without the watcher call: macOS's StatusIndicator,
  /// which is up for the microphone and camera too.
  static func statusIndicator() -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains {
      $0[kCGWindowOwnerName as String] as? String == "Window Server"
        && $0[kCGWindowName as String] as? String == "StatusIndicator"
    }
  }

  /// Whether the bar's band, a full-width SketchyBar window at the top of the main screen, is up.
  static func bandUp() -> Bool {
    let width = CGDisplayBounds(CGMainDisplayID()).width
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
    else { return true }
    return list.contains { w in
      guard (w[kCGWindowOwnerName as String] as? String ?? "").contains("sketchybar"),
            let b = w[kCGWindowBounds as String] as? [String: Any],
            let y = b["Y"] as? Double, let bw = b["Width"] as? Double
      else { return false }
      return y == 0 && bw >= width - 1
    }
  }

  /// The screens asleep or the session locked or switched away (as BarGuard's look): nothing to see.
  static func away() -> Bool {
    guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
          let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool == true || session["kCGSSessionOnConsoleKey"] as? Bool == false
  }
}
