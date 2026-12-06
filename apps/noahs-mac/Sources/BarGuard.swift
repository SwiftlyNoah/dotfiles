// The bar's guard. Every 15 seconds it asks SketchyBar for its band and its clock: the band
// (edge.band, made last) proves the whole config loaded, and the clock's seconds moving since the
// last look prove the Lua loop is alive. Three misses in a row mean the bar is down: the native
// moon comes back (App.swift) until the bar says hello again, and SketchyBar is restarted through
// launchd, at most once a minute and five times an hour (a night of restarts once left launchd
// refusing to start the bar at all), counted in a file so the limit outlives this app. Nothing is
// asked while the screens sleep or the session is locked, when the band can't be seen anyway.
//
// Hammerspoon's watchdog (home/.hammerspoon/init.lua) is the other half: it reloads a SketchyBar
// that runs and answers but lost its windows, and leaves a stopped one alone. This guard owns
// the rest: not running, not answering, half loaded, and the Lua loop dead.
import CoreGraphics
import Foundation

/// A finished command: its exit code and what it printed.
struct Ran: Equatable {
  var code: Int32
  var output: String
}

/// Everything the guard does to the world, so the tests can stand in for each piece.
struct BarWorld {
  /// Runs a command; nil when it couldn't start or was stopped after `timeout` seconds.
  var run: @MainActor (_ args: [String], _ timeout: TimeInterval) async -> Ran?
  var now: @MainActor () -> Date
  /// The screens asleep or the session locked or switched away.
  var away: @MainActor () -> Bool
  var notify: @MainActor (_ title: String, _ message: String) -> Void
  var log: @MainActor (String) -> Void
  /// The restarts of the last hour, kept between launches.
  var limits: URL
}

@MainActor
final class BarGuard {
  static let interval: TimeInterval = 15

  private let sketchybar: String
  private let job: String
  private let world: BarWorld
  private var misses = 0
  private var lastSeconds: String?
  private var busy = false
  /// Whether the bar is down, so the native moon shows; `onDown` hears each change.
  private(set) var down = false {
    didSet { if down != oldValue { onDown?(down) } }
  }
  var onDown: ((Bool) -> Void)?

  /// `job` is SketchyBar's launchd service ("gui/<uid>/<label>"), restarted with `launchctl kickstart -k`.
  init(sketchybar: String, job: String, world: BarWorld) {
    self.sketchybar = sketchybar
    self.job = job
    self.world = world
  }

  /// The bar opened noahsmac://moon, which it does each time it starts.
  func hello() {
    misses = 0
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
    busy = true
    defer { busy = false }
    guard let miss = await probe() else {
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
  private func probe() async -> String? {
    guard let ran = await world.run([sketchybar, "--query", "edge.band", "--query", "clock.seconds"], 2) else {
      return "SketchyBar didn't answer in 2 s"
    }
    guard ran.code == 0, let clock = Self.clock(ran.output) else {
      return "SketchyBar isn't running, or its band or clock is missing"
    }
    defer { lastSeconds = clock.seconds }
    // A clock that isn't on screen isn't updated (SketchyBar runs it only while shown).
    if clock.shown, clock.seconds == lastSeconds { return "the bar's clock stopped at \(clock.seconds)" }
    return nil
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
    var limits = (try? Data(contentsOf: world.limits)).flatMap { try? JSONDecoder().decode(Limits.self, from: $0) } ?? Limits()
    limits.restarts.removeAll { now.timeIntervalSince($0) >= 3600 }
    if let last = limits.restarts.last, now.timeIntervalSince(last) < 60 {
      world.log("bar: \(miss), but SketchyBar was restarted less than a minute ago; holding off")
      return
    }
    if limits.restarts.count >= 5 {
      guard limits.gaveUp.map({ now.timeIntervalSince($0) >= 3600 }) ?? true else { return }
      limits.gaveUp = now
      save(limits)
      world.log("bar: \(miss), after 5 restarts this hour; no more until the hour is up")
      world.notify("The bar is still down", "Noah's Mac restarted SketchyBar five times this hour and it didn't come back, so it's waiting for the hour to end. The moon is in the menu bar meanwhile.")
      return
    }
    limits.restarts.append(now)
    save(limits)
    world.log("bar: \(miss), 3 times in a row; restarting SketchyBar")
    world.notify("The bar restarted", "SketchyBar stopped working, so Noah's Mac restarted it.")
    let ran = await world.run(["/bin/launchctl", "kickstart", "-k", job], 10)
    if ran?.code != 0 { world.log("bar: launchctl kickstart \(job) failed (\(ran.map { "exit \($0.code)" } ?? "no answer in 10 s"))") }
  }

  private func save(_ limits: Limits) {
    try? FileManager.default.createDirectory(at: world.limits.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? JSONEncoder().encode(limits).write(to: world.limits, options: .atomic)
  }
}

extension BarWorld {
  static var live: BarWorld {
    BarWorld(
      run: { await run($0, timeout: $1) },
      now: { .now },
      away: away,
      notify: notify,
      log: logLine,
      limits: FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Noah's Mac/bar-guard.json")
    )
  }

  static func run(_ args: [String], timeout: TimeInterval) async -> Ran? {
    let child = Child(URL(fileURLWithPath: args[0]), Array(args.dropFirst()), onLine: nil)
    do { try child.start() } catch { return nil }
    let timer = DispatchWorkItem { child.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    let end = await child.finished()
    timer.cancel()
    return end.killed ? nil : Ran(code: end.code, output: String(decoding: end.stdout, as: UTF8.self))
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
