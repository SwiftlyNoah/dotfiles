// The bar's guard. Every 15 seconds it asks SketchyBar for its band and its clock: the band
// (edge.band, made last) proves the whole config loaded, and the clock's seconds moving since the
// last look prove the Lua loop is alive. Three misses in a row mean the bar is down: the native
// moon comes back (App.swift) until the bar says hello again, and SketchyBar is restarted through
// launchd, at most once a minute and five times an hour (a night of restarts once left launchd
// refusing to start the bar at all). The restarts are counted in memory, so the limit holds even
// when the file they're copied to can't be written, and read back from it at launch, so the
// limit outlives this app. Nothing is asked while the screens sleep or the session is locked,
// when the band can't be seen anyway. Every step it takes goes to ~/Library/Logs/noahs-mac.log.
//
// Hammerspoon's watchdog (home/.hammerspoon/init.lua) is the other half: it reloads a SketchyBar
// that runs and answers but lost its windows, and leaves a stopped one alone. This guard owns
// the rest: not running, not answering, half loaded, and the Lua loop dead. Each holds off for
// a minute after the other brings the bar back, so they never both restart it in the same
// minute: the watchdog reads this guard's restarts, and this guard reads the watchdog's reloads.
import CoreGraphics
import Foundation

/// Everything the guard does to the world, so the tests can stand in for each piece.
struct BarWorld {
  /// SketchyBar's path, looked up on every look, so a bar installed after launch is found; nil
  /// while there is none.
  var sketchybar: @MainActor () -> String?
  var run: @MainActor (_ args: [String], _ timeout: TimeInterval) async -> Ran
  var now: @MainActor () -> Date
  /// The screens asleep or the session locked or switched away.
  var away: @MainActor () -> Bool
  var notify: @MainActor (_ title: String, _ message: String) -> Void
  var log: @MainActor (String) -> Void
  /// A copy of the last hour's restarts, read at launch.
  var limits: URL
  /// Hammerspoon's watchdog's reloads, {"reloads": [Unix times]}, read before each restart.
  var watchdog: URL
}

@MainActor
final class BarGuard {
  static let interval: TimeInterval = 15

  private let job: String
  private let world: BarWorld
  private var limits: Limits
  private var misses = 0
  private var lastSeconds: String?
  private var busy = false
  /// Whether the bar is down, so the native moon shows; `onDown` hears each change.
  private(set) var down = false {
    didSet { if down != oldValue { onDown?(down) } }
  }
  var onDown: ((Bool) -> Void)?

  /// `job` is SketchyBar's launchd service ("gui/<uid>/<label>"), restarted with `launchctl kickstart -k`.
  init(job: String, world: BarWorld) {
    self.job = job
    self.world = world
    limits = Self.load(world)
  }

  /// The bar opened noahsmac://moon, which it does each time it starts: it is drawing its own
  /// moon, so the native one hides. Only an answer to a look clears the misses, so a bar that
  /// starts, says hello and dies over and over still gets restarted.
  func hello() {
    down = false
  }

  /// One look at the bar, and a restart after the third miss in a row.
  func check() async {
    if world.away() {
      misses = 0
      lastSeconds = nil
      return
    }
    guard !busy else { return }
    // No bar on this Mac, or not yet: the native moon is the only one, and there is nothing to restart.
    guard let sketchybar = world.sketchybar() else {
      misses = 0
      down = true
      return
    }
    busy = true
    defer { busy = false }
    guard let miss = await probe(sketchybar) else {
      misses = 0
      down = false
      return
    }
    misses += 1
    guard misses >= 3 else { return }
    misses = 0
    lastSeconds = nil
    down = true
    await restart(because: miss)
  }

  /// nil when the bar answered with its band and a clock that moved; otherwise what was wrong.
  private func probe(_ sketchybar: String) async -> String? {
    switch await world.run([sketchybar, "--query", "edge.band", "--query", "clock.seconds"], 2) {
    case .timedOut:
      return "SketchyBar didn't answer in 2 s"
    case .failed(let why):
      return "SketchyBar couldn't be asked (\(why))"
    case .exited(let code, let output, let error):
      guard code == 0 else { return "SketchyBar exited \(code)\(Self.saying(error))" }
      guard let clock = Self.clock(output) else { return "SketchyBar answered without its band or clock\(Self.saying(error))" }
      defer { lastSeconds = clock.seconds }
      // A clock that isn't on screen isn't updated (SketchyBar runs it only while shown).
      if clock.shown, clock.seconds == lastSeconds { return "the bar's clock stopped at \(clock.seconds)" }
      return nil
    }
  }

  /// `: <the last line SketchyBar printed to stderr>`, cut short, or nothing when it printed none.
  static func saying(_ stderr: String) -> String {
    guard let line = stderr.split(whereSeparator: \.isNewline).last?.trimmingCharacters(in: .whitespaces),
          !line.isEmpty else { return "" }
    return ": " + (line.count > 120 ? String(line.prefix(119)) + "…" : line)
  }

  /// The clock's seconds and whether it is on screen, from the last of the query's objects
  /// (SketchyBar prints one pretty-printed object per --query, each opening on a line of its own).
  static func clock(_ output: String) -> (seconds: String, shown: Bool)? {
    let start = output.range(of: "\n{", options: .backwards).map { output.index(after: $0.lowerBound) }
    guard let object = try? JSONSerialization.jsonObject(with: Data(output[(start ?? output.startIndex)...].utf8)) as? [String: Any],
          object["name"] as? String == "clock.seconds",
          let seconds = (object["label"] as? [String: Any])?["value"] as? String else { return nil }
    let rects = object["bounding_rects"] as? [String: Any] ?? [:]
    return (seconds, !rects.isEmpty)
  }

  private struct Limits: Codable {
    var restarts: [Date] = []
    var gaveUp: Date?
  }

  private func restart(because miss: String) async {
    let now = world.now()
    // Anything from the future is stale too, so a clock set back can't hold restarts off.
    func stale(_ date: Date) -> Bool { !(0..<3600).contains(now.timeIntervalSince(date)) }
    limits.restarts.removeAll(where: stale)
    if let gaveUp = limits.gaveUp, stale(gaveUp) { limits.gaveUp = nil }
    if let last = limits.restarts.max(), now.timeIntervalSince(last) < 60 {
      world.log("bar: \(miss), but SketchyBar was restarted less than a minute ago; holding off")
      return
    }
    if let reload = lastReload(), (0..<60).contains(now.timeIntervalSince(reload)) {
      world.log("bar: \(miss), but Hammerspoon reloaded SketchyBar less than a minute ago; holding off")
      return
    }
    if limits.restarts.count >= 5 {
      guard limits.gaveUp == nil else { return }
      limits.gaveUp = now
      save()
      world.log("bar: \(miss), after 5 restarts this hour; no more until the hour is up")
      world.notify("The bar is still down", "I restarted it five times this hour, so I'm leaving it until the hour is up. Why is in ~/Library/Logs/noahs-mac.log.")
      return
    }
    limits.restarts.append(now)
    save()
    world.log("bar: \(miss), 3 times in a row; restarting SketchyBar")
    let ran = await world.run(["/bin/launchctl", "kickstart", "-k", job], 10)
    if case .exited(code: 0, _, _) = ran {
      world.notify("The bar restarted", "It stopped working, so I restarted it.")
      return
    }
    let why = switch ran {
    case .exited(let code, _, let error): "exit \(code)\(Self.saying(error))"
    case .timedOut: "no answer in 10 s"
    case .failed(let why): why
    }
    world.log("bar: launchctl kickstart \(job) failed (\(why))")
    world.notify("The bar didn't restart", "It stopped working and launchctl couldn't restart it. Why is in ~/Library/Logs/noahs-mac.log.")
  }

  /// When Hammerspoon's watchdog last reloaded SketchyBar, or nil when its file is missing or
  /// doesn't read, which holds nothing off.
  private func lastReload() -> Date? {
    struct Reloads: Decodable { var reloads: [Double] }
    guard let data = try? Data(contentsOf: world.watchdog),
          let latest = (try? JSONDecoder().decode(Reloads.self, from: data))?.reloads.max() else { return nil }
    return Date(timeIntervalSince1970: latest)
  }

  private static func load(_ world: BarWorld) -> Limits {
    guard let data = try? Data(contentsOf: world.limits) else { return Limits() }
    guard let limits = try? JSONDecoder().decode(Limits.self, from: data) else {
      world.log("bar: \(world.limits.path) isn't a restart count; starting from none")
      return Limits()
    }
    return limits
  }

  private func save() {
    do {
      try FileManager.default.createDirectory(at: world.limits.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(limits).write(to: world.limits, options: .atomic)
    } catch {
      world.log("bar: couldn't copy the restart count to \(world.limits.path) (\(error.localizedDescription))")
    }
  }
}

extension BarWorld {
  static var live: BarWorld {
    BarWorld(
      sketchybar: { Bar.sketchybar },
      run: { await Child.run($0, timeout: $1) },
      now: { .now },
      away: away,
      notify: notify,
      log: logLine,
      limits: FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Noah's Mac/bar-guard.json"),
      watchdog: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/state/bar-watchdog.json")
    )
  }

  static func away() -> Bool {
    guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
          let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool == true || session["kCGSSessionOnConsoleKey"] as? Bool == false
  }

  /// Through terminal-notifier (Homebrew, configuration.nix), as mac-check and mac-update do.
  static func notify(_ title: String, _ message: String) {
    let notifier = "/opt/homebrew/bin/terminal-notifier"
    guard FileManager.default.isExecutableFile(atPath: notifier) else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: notifier)
    process.arguments = ["-title", title, "-message", message, "-group", "noahs-mac-bar"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }
}
