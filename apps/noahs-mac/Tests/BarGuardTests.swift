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
  var now = Date(timeIntervalSince1970: 2_000_000_000)
  var away = false
  var queries = 0
  var timeouts: [TimeInterval] = []
  var kickstarts: [Date] = []
  var notes: [String] = []
  var logs: [String] = []
  var shown: [Bool] = []
  let limits: URL
  private var tick = 0

  init(limits: URL) { self.limits = limits }

  var world: BarWorld {
    BarWorld(
      run: { [unowned self] args, timeout in self.answer(args, timeout) },
      now: { [unowned self] in self.now },
      away: { [unowned self] in self.away },
      notify: { [unowned self] title, _ in self.notes.append(title) },
      log: { [unowned self] in self.logs.append($0) },
      limits: limits
    )
  }

  func makeGuard() -> BarGuard {
    let barGuard = BarGuard(sketchybar: "/fake/sketchybar", job: "gui/501/test.sketchybar", world: world)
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

  private func answer(_ args: [String], _ timeout: TimeInterval) -> Ran? {
    timeouts.append(timeout)
    if args.first == "/bin/launchctl" {
      if args == ["/bin/launchctl", "kickstart", "-k", "gui/501/test.sketchybar"] { kickstarts.append(now) }
      return Ran(code: 0, output: "")
    }
    guard args == ["/fake/sketchybar", "--query", "edge.band", "--query", "clock.seconds"] else { return nil }
    queries += 1
    switch bar {
    case .stopped: return Ran(code: 1, output: "")
    case .hung: return nil
    case .fine: tick += 1
    case .frozen, .hidden: break
    }
    return Ran(code: 0, output: Self.output(seconds: String(format: ":%02d AM", tick % 60), shown: bar != .hidden))
  }

  /// What `sketchybar --query edge.band --query clock.seconds` prints, cut down.
  static func output(seconds: String, shown: Bool) -> String {
    let rects = shown ? "\n\t\t\"display-1\": {\n\t\t\t\"origin\": [ 3368.0, 0.0 ]\n\t\t}\n\t" : ""
    return """
    {
    \t"name": "edge.band",
    \t"type": "bracket",
    \t"label": {
    \t\t"value": ""
    \t}
    }
    {
    \t"name": "clock.seconds",
    \t"type": "item",
    \t"label": {
    \t\t"value": "\(seconds)"
    \t},
    \t"bounding_rects": {\(rects)}
    }

    """
  }
}

extension Tester {
  func guardTests() async {
    func fake() -> FakeBar { FakeBar(limits: scratch.appending(path: "bar-guard-\(UUID().uuidString).json")) }

    await test("the clock's seconds come from the last object of the query") {
      let seen = BarGuard.clock(FakeBar.output(seconds: ":05 AM", shown: true))
      equal(seen?.seconds, ":05 AM")
      equal(seen?.shown, true)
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

    await test("the real runner answers, and stops a command that runs past its timeout") {
      equal(await BarWorld.run(["/bin/echo", "hello"], timeout: 2), Ran(code: 0, output: "hello\n"))
      equal(await BarWorld.run(["/usr/bin/false"], timeout: 2), Ran(code: 1, output: ""))
      let start = Date()
      equal(await BarWorld.run(["/bin/sleep", "5"], timeout: 0.3), nil)
      expect(Date().timeIntervalSince(start) < 2, "stopped at the timeout")
      equal(await BarWorld.run(["/nonexistent/sketchybar"], timeout: 2), nil)
    }
  }
}
