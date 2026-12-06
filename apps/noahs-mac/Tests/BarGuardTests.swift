// The bar guard's tests: a fake SketchyBar, clock, launchd and screens stand in for the world
// (BarWorld), so nothing here ever reaches the real bar or a real launchd job.
import Foundation

/// The world as the guard sees it, scripted by a test.
@MainActor
final class FakeBar {
  /// fine: answers with the clock moving; stopped: not running or half loaded (exit 1); hung: no
  /// answer in time; frozen: the clock stopped on screen; hidden: the clock stopped off screen.
  enum State { case fine, stopped, hung, frozen, hidden }

  var bar = State.fine
  /// Whether SketchyBar is installed at all.
  var installed = true
  var now = Date(timeIntervalSince1970: 2_000_000_000)
  var away = false
  var queries = 0
  var timeouts: [TimeInterval] = []
  var kickstarts: [Date] = []
  var notes: [String] = []
  var messages: [String] = []
  var logs: [String] = []
  var shown: [Bool] = []
  /// What launchctl exits with, or nil when it never answers.
  var launchctl: Int32? = 0
  /// While set, the next query waits here until the test resumes it.
  var hold = false
  var held: CheckedContinuation<Void, Never>?
  let limits: URL
  /// Hammerspoon's watchdog's reloads; nothing there unless a test writes it.
  let watchdog: URL
  private var tick = 0

  init(limits: URL) {
    self.limits = limits
    watchdog = limits.deletingPathExtension().appendingPathExtension("watchdog.json")
  }

  /// Hammerspoon's watchdog's file as it writes it, with reloads `ago` seconds before now.
  func reloaded(_ ago: TimeInterval...) throws {
    let times = ago.map { Int(now.timeIntervalSince1970 - $0) }
    try Data("{\n  \"reloads\": \(times)\n}\n".utf8).write(to: watchdog)
  }

  var world: BarWorld {
    BarWorld(
      sketchybar: { [unowned self] in self.installed ? "/fake/sketchybar" : nil },
      run: { [unowned self] args, timeout in await self.answer(args, timeout) },
      now: { [unowned self] in self.now },
      away: { [unowned self] in self.away },
      notify: { [unowned self] title, message in
        self.notes.append(title)
        self.messages.append(message)
      },
      log: { [unowned self] in self.logs.append($0) },
      limits: limits,
      watchdog: watchdog
    )
  }

  func makeGuard() -> BarGuard {
    let barGuard = BarGuard(job: "gui/501/test.sketchybar", world: world)
    barGuard.onDown = { [unowned self] in self.shown.append($0) }
    return barGuard
  }

  /// Checks `count` times, 15 seconds apart.
  func check(_ barGuard: BarGuard, _ count: Int) async {
    for _ in 0..<count {
      await barGuard.check()
      now += BarGuard.interval
    }
  }

  private func answer(_ args: [String], _ timeout: TimeInterval) async -> Ran {
    timeouts.append(timeout)
    if args.first == "/bin/launchctl" {
      guard args == ["/bin/launchctl", "kickstart", "-k", "gui/501/test.sketchybar"] else { return .failed("not the test job") }
      kickstarts.append(now)
      guard let launchctl else { return .timedOut }
      return .exited(code: launchctl, output: "", error: launchctl == 0 ? "" : "Could not find service in domain\n")
    }
    guard args == ["/fake/sketchybar", "--query", "edge.band", "--query", "clock.seconds"] else { return .failed("not the fake bar") }
    queries += 1
    if hold {
      hold = false
      await withCheckedContinuation { held = $0 }
    }
    switch bar {
    case .stopped: return .exited(code: 1, output: "", error: Self.notFound)
    case .hung: return .timedOut
    case .fine: tick += 1
    case .frozen, .hidden: break
    }
    return .exited(code: 0, output: Self.output(seconds: String(format: ":%02d AM", tick % 60), shown: bar != .hidden))
  }

  /// What the real `sketchybar --query edge.band --query clock.seconds` printed (Fixtures/bar),
  /// with its clock at ":42 AM" and on screen.
  static let query = try! String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Fixtures/bar/query.txt"), encoding: .utf8)
  static let seconds = "\"value\": \":42 AM\""
  /// What SketchyBar prints to stderr when the band isn't there.
  static let notFound = "[!] Query: Item 'edge.band' not found\n"
  static let clockRect = "\t\t\"display-1\": {\n\t\t\t\"origin\": [ 3368.000000, 0.000000 ],\n\t\t\t\"size\": [ 56.000000, 40.000000 ]\n\t\t}\n"

  /// The real query's output with the clock at `seconds`, and off screen unless `shown`.
  static func output(seconds: String, shown: Bool) -> String {
    let moved = query.replacingOccurrences(of: Self.seconds, with: "\"value\": \"\(seconds)\"")
    return shown ? moved : moved.replacingOccurrences(of: clockRect, with: "")
  }
}

extension Tester {
  func guardTests() async {
    func fake() -> FakeBar { FakeBar(limits: scratch.appending(path: "bar-guard-\(UUID().uuidString).json")) }

    await test("the clock's seconds come from the last object of the real query's output") {
      let real = BarGuard.clock(FakeBar.query)
      equal(real?.seconds, ":42 AM")
      equal(real?.shown, true)
      expect(FakeBar.query.components(separatedBy: FakeBar.seconds).count == 2, "the fixture's clock reads :42 AM once")
      expect(FakeBar.query.components(separatedBy: FakeBar.clockRect).count == 2, "the fixture's clock is on screen once")
      equal(BarGuard.clock(FakeBar.output(seconds: ":05 AM", shown: true))?.seconds, ":05 AM")
      equal(BarGuard.clock(FakeBar.output(seconds: ":05 AM", shown: false))?.shown, false)
      expect(BarGuard.clock("{\n\t\"name\": \"edge.band\"\n}\n") == nil, "a band without the clock isn't read as the clock")
      expect(BarGuard.clock("") == nil, "no output reads as nothing")
    }

    await test("a bar that answers with a moving clock is left alone") {
      let f = fake()
      let g = f.makeGuard()
      await f.check(g, 20)
      equal(f.queries, 20)
      equal(Set(f.timeouts), [2])
      equal(f.kickstarts, [])
      equal(f.notes, [])
      equal(f.shown, [])
      equal(f.logs, [])
    }

    await test("a stopped bar is restarted through launchd on the third miss in a row, and the moon shows") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 2)
      equal(f.kickstarts.count, 0)
      equal(f.shown, [])
      await f.check(g, 1)
      equal(f.kickstarts.count, 1)
      equal(f.shown, [true])
      equal(f.notes, ["The bar restarted"])
      expect(f.logs.contains { $0.contains("restarting SketchyBar") }, "the restart is logged: \(f.logs)")
      equal(f.timeouts.last, 10)
    }

    await test("misses only count in a row") {
      let f = fake()
      let g = f.makeGuard()
      for bar in [FakeBar.State.stopped, .stopped, .fine, .stopped, .stopped, .fine, .hung, .hung] {
        f.bar = bar
        await f.check(g, 1)
      }
      equal(f.kickstarts.count, 0)
    }

    await test("a query that doesn't answer in 2 s is a miss") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .hung
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      expect(f.logs.contains { $0.contains("didn't answer in 2 s") }, "the timeout is logged: \(f.logs)")
    }

    await test("a clock that stopped on screen is a miss; one off screen isn't") {
      let f = fake()
      let g = f.makeGuard()
      await f.check(g, 1)
      f.bar = .hidden
      await f.check(g, 10)
      equal(f.kickstarts.count, 0)
      f.bar = .frozen
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      expect(f.logs.contains { $0.contains("clock stopped") }, "the stopped clock is logged: \(f.logs)")
    }

    await test("at most one restart a minute and five an hour, with one notice when it gives up") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 4 * 60 * 2) // two hours
      let gaps = zip(f.kickstarts, f.kickstarts.dropFirst()).map { $1.timeIntervalSince($0) }
      expect(gaps.allSatisfy { $0 >= 60 }, "restarts a minute apart or more: \(gaps)")
      for start in f.kickstarts {
        let inHour = f.kickstarts.filter { $0 >= start && $0.timeIntervalSince(start) < 3600 }
        expect(inHour.count <= 5, "five restarts an hour at most, saw \(inHour.count)")
      }
      equal(f.kickstarts.count, 10)
      equal(f.notes.filter { $0 == "The bar restarted" }.count, 10)
      equal(f.notes.filter { $0 == "The bar is still down" }.count, 2)
      expect(f.logs.contains { $0.contains("less than a minute ago; holding off") }, "the minute's hold is logged")
      expect(f.logs.contains { $0.contains("after 5 restarts this hour") }, "giving up is logged")
    }

    await test("a restart waits until a minute after Hammerspoon's watchdog last reloaded the bar") {
      let f = fake()
      let g = f.makeGuard()
      let start = f.now
      try f.reloaded(3000, 20)
      f.bar = .stopped
      await f.check(g, 3) // the third miss comes 50 s after the reload
      equal(f.kickstarts, [])
      equal(f.shown, [true])
      expect(f.logs.contains { $0.contains("Hammerspoon reloaded SketchyBar less than a minute ago; holding off") }, "the hold is logged: \(f.logs)")
      await f.check(g, 3)
      equal(f.kickstarts, [start + 75])
    }

    await test("a watchdog file that is missing, doesn't read, or holds no reload in the last minute holds nothing off") {
      let cases: [(String, @MainActor (FakeBar) throws -> Void)] = [
        ("missing", { _ in }),
        ("not JSON", { try Data("not json".utf8).write(to: $0.watchdog) }),
        ("no list", { try Data("{\"reloads\": {}}".utf8).write(to: $0.watchdog) }),
        ("a folder", { try FileManager.default.createDirectory(at: $0.watchdog, withIntermediateDirectories: true) }),
        ("two minutes old", { try $0.reloaded(120) }),
        ("from the future", { try $0.reloaded(-120) }),
      ]
      for (name, setUp) in cases {
        let f = fake()
        try setUp(f)
        let g = f.makeGuard()
        f.bar = .stopped
        await f.check(g, 3)
        expect(f.kickstarts.count == 1, "\(name): restarted on the third miss, saw \(f.kickstarts.count)")
      }
    }

    await test("the restart limits outlive a restart of the app") {
      let f = fake()
      f.bar = .stopped
      await f.check(f.makeGuard(), 27) // restarts at 30, 120, 210, 300 and 390 s
      equal(f.kickstarts.count, 5)
      f.notes = []
      f.now += 60
      await f.check(f.makeGuard(), 3) // a new launch a minute later, still inside the hour
      equal(f.kickstarts.count, 5)
      equal(f.notes, ["The bar is still down"])
      f.now += 3600
      await f.check(f.makeGuard(), 3)
      equal(f.kickstarts.count, 6)
    }

    await test("nothing is asked while the screens sleep or the session is locked, and misses start over after") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 2)
      f.away = true
      await f.check(g, 40)
      equal(f.queries, 2)
      f.away = false
      await f.check(g, 2)
      equal(f.kickstarts.count, 0)
      await f.check(g, 1)
      equal(f.kickstarts.count, 1)
    }

    await test("the native moon shows while the bar is down and hides when the bar says hello or answers") {
      let f = fake()
      let g = f.makeGuard()
      g.hello()
      equal(f.shown, [])
      f.bar = .stopped
      await f.check(g, 3)
      equal(f.shown, [true])
      g.hello()
      equal(f.shown, [true, false])
      await f.check(g, 3)
      equal(f.shown, [true, false, true])
      f.bar = .fine
      await f.check(g, 1)
      equal(f.shown, [true, false, true, false])
      expect(!g.down, "the bar is up")
    }

    await test("the restart limits hold when their file can't be written") {
      let f = FakeBar(limits: URL(fileURLWithPath: "/dev/null/bar-guard.json"))
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 4 * 60 * 2) // two hours
      equal(f.kickstarts.count, 10)
      equal(f.notes.filter { $0 == "The bar restarted" }.count, 10)
      expect(f.logs.contains { $0.contains("couldn't copy the restart count") }, "the failed copy is logged: \(f.logs)")
    }

    await test("a limits file that isn't a restart count starts the count over") {
      let f = fake()
      try Data("not json".utf8).write(to: f.limits)
      let g = f.makeGuard()
      expect(f.logs.contains { $0.contains("isn't a restart count") }, "the bad file is logged: \(f.logs)")
      f.bar = .stopped
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: f.limits)) as? [String: Any]
      equal((saved?["restarts"] as? [Any])?.count, 1)
    }

    await test("a clock set back doesn't hold restarts off") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      f.now -= 2 * 3600
      await f.check(g, 3)
      equal(f.kickstarts.count, 2)
      await f.check(g, 4 * 30) // half an hour: it gives up after five restarts
      equal(f.kickstarts.count, 6)
      equal(f.notes.filter { $0 == "The bar is still down" }.count, 1)
      f.now -= 2 * 3600 // the restarts and the give-up are now in the future
      await f.check(g, 4 * 30)
      equal(f.kickstarts.count, 11)
      equal(f.notes.filter { $0 == "The bar is still down" }.count, 2)
    }

    await test("a restart launchctl refuses isn't reported as done, and still counts") {
      let f = fake()
      let g = f.makeGuard()
      f.launchctl = 113
      f.bar = .stopped
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      equal(f.notes, ["The bar didn't restart"])
      expect(f.logs.contains { $0.contains("failed (exit 113: Could not find service in domain)") }, "the failure is logged: \(f.logs)")
      await f.check(g, 4 * 50) // the rest of the hour
      equal(f.kickstarts.count, 5)
      equal(f.notes.filter { $0 == "The bar restarted" }.count, 0)
    }

    await test("a look while another is still waiting on SketchyBar does nothing") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      f.hold = true
      let first = Task { await g.check() }
      while f.held == nil { await Task.yield() }
      for _ in 0..<5 { await g.check() }
      equal(f.queries, 1)
      f.held?.resume()
      await first.value
      await f.check(g, 2)
      equal(f.queries, 3)
      equal(f.kickstarts.count, 1)
    }

    await test("the real runner answers with stdout and stderr, stops a command that runs past its timeout, and says why one can't start") {
      equal(await Child.run(["/bin/echo", "hello"], timeout: 2), .exited(code: 0, output: "hello\n"))
      equal(await Child.run(["/usr/bin/false"], timeout: 2), .exited(code: 1, output: ""))
      equal(await Child.run(["/bin/sh", "-c", "echo out; echo why >&2; exit 3"], timeout: 2), .exited(code: 3, output: "out\n", error: "why\n"))
      let start = Date()
      equal(await Child.run(["/bin/sleep", "5"], timeout: 0.3), .timedOut)
      expect(Date().timeIntervalSince(start) < 2, "stopped at the timeout")
      let missing = await Child.run(["/nonexistent/sketchybar"], timeout: 2)
      guard case .failed(let why) = missing else { return expect(false, "a missing command is .failed, got \(missing)") }
      expect(!why.isEmpty, "the reason is given")
    }

    await test("a SketchyBar that can't start is logged as such, not as a timeout") {
      let f = fake()
      var world = f.world
      world.run = { _, _ in .failed("The file doesn't exist.") }
      let g = BarGuard(job: "gui/501/test.sketchybar", world: world)
      for _ in 0..<3 { await g.check() }
      expect(f.logs.contains { $0.contains("couldn't be asked (The file doesn't exist.)") }, "the cause is logged: \(f.logs)")
      expect(!f.logs.contains { $0.contains("didn't answer") }, "not logged as a timeout: \(f.logs)")
    }

    await test("a miss is logged with what SketchyBar said, its last stderr line cut short") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      await f.check(g, 3)
      expect(f.logs.contains { $0.hasPrefix("bar: SketchyBar exited 1: [!] Query: Item 'edge.band' not found, 3 times") }, "the reason is logged: \(f.logs)")
      equal(BarGuard.saying(""), "")
      equal(BarGuard.saying("first\n  last  \n\n"), ": last")
      equal(BarGuard.saying(String(repeating: "x", count: 300)), ": " + String(repeating: "x", count: 119) + "…")
    }

    await test("a bar that says hello between misses is still restarted on the third, its moon hidden meanwhile") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      for _ in 0..<2 {
        await f.check(g, 1)
        g.hello()
      }
      equal(f.kickstarts.count, 0)
      await f.check(g, 1)
      equal(f.kickstarts.count, 1)
      equal(f.shown, [true])
      g.hello()
      equal(f.shown, [true, false])
    }

    await test("a launchctl that doesn't answer in 10 s isn't reported as a restart") {
      let f = fake()
      let g = f.makeGuard()
      f.launchctl = nil
      f.bar = .stopped
      await f.check(g, 3)
      equal(f.kickstarts.count, 1)
      equal(f.timeouts.last, 10)
      equal(f.notes, ["The bar didn't restart"])
      expect(f.logs.contains { $0.contains("failed (no answer in 10 s)") }, "the timeout is logged: \(f.logs)")
    }

    await test("with no SketchyBar installed the native moon shows and nothing is asked; once it is, the guard looks") {
      let f = fake()
      let g = f.makeGuard()
      f.installed = false
      await f.check(g, 10)
      equal(f.queries, 0)
      equal(f.kickstarts.count, 0)
      equal(f.shown, [true])
      f.installed = true
      await f.check(g, 1)
      equal(f.queries, 1)
      equal(f.shown, [true, false])
    }

    await test("a notice that something is wrong says where the log is, and never promises a moon the band may cover") {
      let f = fake()
      let g = f.makeGuard()
      f.bar = .stopped
      f.launchctl = 113
      await f.check(g, 4 * 60) // an hour: refused restarts, then it gives up
      equal(Set(f.notes), ["The bar didn't restart", "The bar is still down"])
      for message in f.messages {
        expect(message.contains("~/Library/Logs/noahs-mac.log"), "names the log: \(message)")
        expect(!message.contains("menu bar"), "no promise of the menu bar: \(message)")
      }
    }
  }
}
