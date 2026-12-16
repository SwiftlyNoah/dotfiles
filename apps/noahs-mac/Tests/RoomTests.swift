// The Room menu's tests (test.sh runs them): the menu built from the room fixtures, the moon's
// color, the CLI's exit codes, and the live feed against Tests/fake-noah. Plain asserts, no
// XCTest, since the app is built with swiftc alone.
import Foundation

@main
@MainActor
struct RoomTests {
  static func main() async {
    if ProcessInfo.processInfo.environment["ROOM_HARNESS"] == "1" { await harness() }
    let t = Tester()
    await t.all()
    t.finish()
  }
}

/// The test binary run again as a stand-in for the app: a live feed with a watch child, the
/// app's signal handling, and nothing else, until a signal ends it.
@MainActor
func harness() async -> Never {
  let env = ProcessInfo.processInfo.environment
  let feed = RoomFeed(cli: RoomCLI(noah: URL(fileURLWithPath: env["FAKE_NOAH"]!), timeout: 10), backoff: [0.05])
  feed.start()
  Termination.onSignal { feed.stop() }
  while true { try? await Task.sleep(for: .seconds(60)) }
}

func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

@MainActor
final class Tester {
  private var passed = 0
  private var failedTests = 0
  private var failed: [String] = []
  private var current = ""

  let fixtures = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ROOM_FIXTURES"]!)
  let fakeNoah = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FAKE_NOAH"]!)
  let scratch = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TEST_SCRATCH"]!)
  let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  let zone = TimeZone(identifier: "America/New_York")!
  private var control: URL!

  // MARK: Harness

  func test(_ name: String, _ body: () async throws -> Void) async {
    current = name
    control = scratch.appending(path: "fake-\(passed + failedTests)")
    try? FileManager.default.createDirectory(at: control, withIntermediateDirectories: true)
    setenv("FAKE_NOAH_DIR", control.path, 1)
    let before = failed.count
    do { try await body() } catch { failed.append("\(name): threw \(error)") }
    if failed.count == before {
      passed += 1
      print("ok    \(name)")
    } else {
      failedTests += 1
      print("FAIL  \(name)")
    }
  }

  func expect(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { failed.append("\(current) (line \(line)): \(what)") }
  }

  func equal<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    if a != b { failed.append("\(current) (line \(line)): got \(a), wanted \(b)") }
  }

  func finish() {
    for f in failed { print("  \(f)") }
    print("\(passed) passed, \(failedTests) failed")
    exit(failed.isEmpty ? 0 : 1)
  }

  func data(_ path: String) -> Data { try! Data(contentsOf: fixtures.appending(path: path)) }
  func room(_ path: String) -> RoomNow { RoomNow.decode(data(path))! }

  /// A fixture with some of its fields changed.
  func room(_ path: String, _ change: (inout [String: Any]) -> Void) -> RoomNow {
    var object = try! JSONSerialization.jsonObject(with: data(path)) as! [String: Any]
    change(&object)
    return RoomNow.decode(try! JSONSerialization.data(withJSONObject: object))!
  }

  func at(_ iso: String) -> Date { Room.date(iso)! }

  func set(_ name: String, _ value: String) {
    try! value.write(to: control.appending(path: name), atomically: true, encoding: .utf8)
  }

  var calls: [String] {
    ((try? String(contentsOf: control.appending(path: "calls"), encoding: .utf8)) ?? "")
      .split(separator: "\n").map(String.init)
  }

  var cli: RoomCLI { RoomCLI(noah: fakeNoah, timeout: 10) }

  var watchPid: Int32? {
    (try? String(contentsOf: control.appending(path: "watch-pid"), encoding: .utf8))
      .flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
  }

  func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
  }

  func menu(_ state: RoomState, now: String = "2030-01-15T20:41:10-05:00", page: Bool = true, scenes: [RoomScene]? = nil) -> RoomMenu {
    RoomMenu.build(state, now: at(now), zone: zone, pageAvailable: page, scenes: scenes)
  }

  /// The export of a room service with the fun scenes: Party, Campfire and Aurora, one scene it
  /// can't read, and the older fixture's scenes.
  var funScenes: RoomScenes { RoomScenes.decode(try! Data(contentsOf: tests.appending(path: "scenes-public-fun.json")))! }

  /// Every word the menu shows.
  func words(_ menu: RoomMenu) -> [String] {
    func walk(_ entries: [RoomEntry]) -> [String] {
      entries.flatMap { entry -> [String] in
        switch entry {
        case .info(let text): [text]
        case .item(let item): [item.title] + (item.subtitle.map { [$0] } ?? [])
        case .submenu(let title, let inner, let subtitle): [title] + (subtitle.map { [$0] } ?? []) + walk(inner)
        case .separator: []
        }
      }
    }
    return [menu.header] + walk(menu.entries)
  }

  func items(_ menu: RoomMenu) -> [RoomEntry.Item] {
    func walk(_ entries: [RoomEntry]) -> [RoomEntry.Item] {
      entries.flatMap { entry -> [RoomEntry.Item] in
        switch entry {
        case .item(let item): [item]
        case .submenu(_, let inner, _): walk(inner)
        default: []
        }
      }
    }
    return walk(menu.entries)
  }

  func infos(_ menu: RoomMenu) -> [String] {
    menu.entries.compactMap { if case .info(let text) = $0 { text } else { nil } }
  }

  /// The checked scene items (the wake-up lights and wake-up time items have checks of their own).
  func sceneChecks(_ menu: RoomMenu) -> [String] {
    items(menu).filter { item in
      switch item.action {
      case .scene, .roomOff: item.checked
      default: false
      }
    }.map(\.title)
  }

  /// A submenu's entries by its title, searched at every depth.
  func submenu(_ title: String, in entries: [RoomEntry]) -> (entries: [RoomEntry], subtitle: String?)? {
    for entry in entries {
      guard case .submenu(let t, let inner, let subtitle) = entry else { continue }
      if t == title { return (inner, subtitle) }
      if let found = submenu(title, in: inner) { return found }
    }
    return nil
  }

  func topTitles(_ menu: RoomMenu) -> [String] {
    menu.entries.compactMap { entry in
      switch entry {
      case .info(let text): "i:\(text)"
      case .item(let item): item.title
      case .submenu(let title, _, _): "\(title) >"
      case .separator: "-"
      }
    }
  }

  // MARK: Tests

  func all() async {
    await menuTests()
    await iconTests()
    await outcomeTests()
    await cliTests()
    await remoteTests()
    await feedTests()
    await menuExportTests()
    await guardTests()
    await switcherTests()
    await barLookTests()
  }

  func menuTests() async {
    await test("the evening status reads as the contract's menu") {
      let m = menu(.live(room("cli/status.json")))
      equal(m.header, "Room · Evening · 70.5°F")
      equal(topTitles(m), [
        "i:Automations on · at the desk", "Focus", "Watch", "More scenes >", "Room off", "Keyboard >", "-",
        "Leaving", "Going to bed", "Pause automations for an hour", "Wake-up lights", "Wake-up time >", "-",
        "i:Next: Late at 10:00 pm", "Open room page",
      ])
      let leaving = items(m).first { $0.action == .leaving }
      equal(leaving?.subtitle, "Away until I'm back")
      equal(leaving?.checked, false)
      let off = items(m).first { $0.action == .roomOff }
      equal(off?.subtitle, "Automations stay on")
      equal(off?.checked, false)
      equal(items(m).first { $0.action == .bed }?.subtitle, "Lights out now")
      expect(items(m).allSatisfy { $0.enabled }, "every action is enabled while live")
    }

    await test("Focus and Watch carry ⌃⌥F and ⌃⌥W") {
      let m = items(menu(.live(room("cli/status.json"))))
      let focus = m.first { $0.action == .scene("focus") && $0.hotkey != nil }
      let watch = m.first { $0.action == .scene("watch") && $0.hotkey != nil }
      equal(focus?.hotkey?.glyphs, "⌃⌥F")
      equal(watch?.hotkey?.glyphs, "⌃⌥W")
      equal(m.filter { $0.hotkey != nil }.count, 2)
      equal(RoomMenu.hotkeys["focus"]?.letter, "f")
    }

    await test("More scenes lists every scene but Away, in families, with the current one checked") {
      let m = menu(.live(room("cli/status.json")))
      guard case .submenu(_, let inner, _)? = m.entries.first(where: { if case .submenu = $0 { true } else { false } }) else {
        return expect(false, "no submenu")
      }
      let titles = inner.map { entry -> String in
        if case .item(let item) = entry { item.title } else { "-" }
      }
      equal(titles, [
        "Arrive", "Arrive late", "Focus", "Evening", "Bright", "-", "Call", "Watch", "Lilac Moon", "-",
        "Wind down", "Last call", "Lights out", "Night path", "Wake",
      ])
      equal(sceneChecks(m), ["Evening"])
      expect(inner.allSatisfy { if case .item(let i) = $0 { i.dot != nil && i.hotkey == nil } else { true } },
             "submenu scenes have dots and no hotkeys")
    }

    await test("with the fun scenes: Party at the top with ⌃⌥P, the fun family in More scenes after the moods") {
      let fun = funScenes
      let m = menu(.live(room("cli/status.json")), scenes: fun.scenes)
      equal(Array(topTitles(m).prefix(5)), ["i:Automations on · at the desk", "Focus", "Watch", "Party", "More scenes >"])
      let party = m.entries.compactMap { if case .item(let i) = $0, i.action == .scene("party") { i } else { nil } }.first
      equal(party?.hotkey?.glyphs, "⌃⌥P")
      equal(party?.dot, nil)
      equal(party?.enabled, true)
      equal(RoomMenu.topScenes(fun.scenes), ["focus", "watch", "party"])
      guard let more = submenu("More scenes", in: m.entries) else { return expect(false, "no More scenes") }
      let titles = more.entries.map { entry -> String in
        if case .item(let item) = entry { item.title } else { "-" }
      }
      // The export's own order and names inside each family; Away is Room off's.
      equal(titles, ["Focus", "Fan only", "-", "Lilac Moon", "-", "Party", "Campfire", "Aurora", "-", "Lights out"])
      expect(more.entries.allSatisfy { if case .item(let i) = $0 { i.dot != nil && i.hotkey == nil } else { true } },
             "submenu scenes have dots and no hotkeys")
      equal(sceneChecks(menu(.live(room("cli/status.json") { o in o["scene"] = ["last": "party"] }), scenes: fun.scenes)),
            ["Party", "Party"])
      equal(fun.dots["party"], ["#ea9a97", "#9ccfd8"])
      equal(fun.dots["campfire"], ["#e5622e"])
      // A light in a shape the app doesn't know shows no color, and a scene it can't read is left
      // out without losing the rest.
      equal(fun.dots["aurora"], ["#3e8fb0"])
      equal(fun.scenes.count, 7)
      equal(fun.scenes.first { $0.key == "party" }, RoomScene(key: "party", name: "Party", family: "fun"))
      equal(Room.sceneName("party"), "Party")
      equal(Room.sceneName("night-path"), "Night path")
      equal(Room.sceneName("campfire", among: fun.scenes), "Campfire")
      equal(Room.sceneName("sunrise-glow"), "Sunrise glow")
    }

    await test("an older room service: no Party and no ⌃⌥P, and before the export answers, the fixed scenes") {
      let older = RoomScenes.decode(try! Data(contentsOf: tests.appending(path: "scenes-public.json")))!
      equal(RoomMenu.topScenes(older.scenes), ["focus", "watch"])
      equal(RoomMenu.topScenes(nil), ["focus", "watch"])
      let m = menu(.live(room("cli/status.json")), scenes: older.scenes)
      expect(!topTitles(m).contains("Party"), "no Party")
      equal(items(m).filter { $0.hotkey != nil }.map(\.title), ["Focus", "Watch"])
      // An empty list is no list: the fixed scenes, as before the export answers.
      equal(Room.listed([]).flatMap { $0 }.map(\.key), Room.listed(nil).flatMap { $0 }.map(\.key))
      equal(Room.listed(nil).count, 3)
    }

    await test("Room off runs the away scene; the other actions map to their commands") {
      equal(RoomAction.roomOff.command, ["scene", "away"])
      equal(RoomAction.scene("lilac-moon").command, ["scene", "lilac-moon"])
      equal(RoomAction.leaving.command, ["leaving"])
      equal(RoomAction.bed.command, ["bed"])
      equal(RoomAction.pause.command, ["pause", "--for", "1h"])
      equal(RoomAction.resume.command, ["resume"])
      equal(RoomAction.openPage.command, nil)
    }

    await test("the wake-up lights: checked while on, a click turns them off; off until a day says so") {
      let on = room("cli/status.json")
      equal(on.wakeLights, RoomNow.WakeLights(on: true, until: nil))
      let item = items(menu(.live(on))).first { $0.title == "Wake-up lights" }
      equal(item?.action, .wakeLights(false))
      equal(item?.checked, true)
      equal(item?.subtitle, nil)
      equal(topTitles(menu(.live(on))).firstIndex(of: "Wake-up lights"), topTitles(menu(.live(on))).firstIndex(of: "Pause automations for an hour").map { $0 + 1 })
      let off = items(menu(.live(room("status-wake-lights-off.json")))).first { $0.title == "Wake-up lights" }
      equal(off?.action, .wakeLights(true))
      equal(off?.checked, false)
      equal(off?.subtitle, "Off until Sat Jan 19")
      let always = room("status-wake-lights-off.json") { o in o["wake_lights"] = ["on": false, "until": NSNull()] }
      equal(items(menu(.live(always))).first { $0.title == "Wake-up lights" }?.subtitle, "Off every morning")
      // An older room service has no setting: no item.
      let old = room("cli/status.json") { o in o.removeValue(forKey: "wake_lights") }
      expect(!topTitles(menu(.live(old))).contains("Wake-up lights"), "no item without the setting")
      equal(RoomAction.wakeLights(false).command, ["wake", "off"])
      equal(RoomAction.wakeLights(true).command, ["wake", "on"])
    }

    await test("the wake-up time: its time and source, Use sleep schedule, a few times for tomorrow only, and every morning") {
      let auto = room("cli/status.json")
      equal(auto.wakeTime?.at, "08:00")
      equal(auto.wakeTime?.source, "sleep_schedule")
      let m = menu(.live(auto))
      equal(topTitles(m).firstIndex(of: "Wake-up time >"), topTitles(m).firstIndex(of: "Wake-up lights").map { $0 + 1 })
      guard let top = submenu("Wake-up time", in: m.entries) else { return expect(false, "no Wake-up time submenu") }
      equal(top.subtitle, "8:00 am from the sleep schedule")
      func outline(_ entries: [RoomEntry]) -> [String] {
        entries.map { entry -> String in
          switch entry {
          case .item(let item): item.title
          case .submenu(let title, _, _): "\(title) >"
          case .separator: "-"
          case .info(let text): "i:\(text)"
          }
        }
      }
      // Tomorrow only right there, half an hour either way or an hour later than usual; every
      // morning one level in; any other minute, either way, through the picker.
      equal(outline(top.entries), [
        "Use sleep schedule", "-", "i:Tomorrow only · Wed Jan 16", "7:30 am", "8:30 am", "9:00 am", "-",
        "Every morning >", "Pick a time",
      ])
      let useSleep = items(m).first { $0.action == .wakeTime(nil, tomorrow: false) }
      equal(useSleep?.checked, true)
      equal(useSleep?.subtitle, "8:00 am")
      let tomorrow = top.entries.compactMap { entry -> RoomEntry.Item? in
        if case .item(let i) = entry, case .wakeTime(_?, true) = i.action { i } else { nil }
      }
      equal(tomorrow.map(\.action), [.wakeTime("07:30", tomorrow: true), .wakeTime("08:30", tomorrow: true), .wakeTime("09:00", tomorrow: true)])
      equal(tomorrow.map(\.subtitle), ["Half an hour earlier", "Half an hour later", "An hour later"])
      equal(items(m).filter { $0.title == "Pick a time" }.map(\.action), [.pickWakeTime(tomorrow: true)])
      guard let every = submenu("Every morning", in: m.entries) else { return expect(false, "no Every morning") }
      let titles = { (entries: [RoomEntry]) in
        entries.compactMap { entry -> String? in
          if case .item(let i) = entry, case .wakeTime(_?, _) = i.action { i.title } else { nil }
        }
      }
      // An hour either side of the next wake time, every half hour: five rows.
      equal(outline(every.entries), ["7:00 am", "7:30 am", "8:00 am", "8:30 am", "9:00 am"])
      equal(every.subtitle, nil)
      expect(items(m).filter { if case .wakeTime(_?, _) = $0.action { $0.checked } else { false } }.isEmpty, "no time checked by the sleep schedule")
      expect(items(m).filter { if case .wakeTime = $0.action { true } else { false } }.allSatisfy(\.enabled), "enabled while live")
      expect(items(menu(.down)).allSatisfy { $0.action == .openPage || !$0.enabled }, "nothing to pick while down")

      // Every morning 7:30 with 9:00 tomorrow only.
      let set = menu(.live(room("status-wake-time.json")), now: "2030-01-16T02:10:10-05:00")
      guard let setTop = submenu("Wake-up time", in: set.entries) else { return expect(false, "no Wake-up time") }
      equal(setTop.subtitle, "9:00 am tomorrow only")
      equal(items(set).first { $0.action == .wakeTime(nil, tomorrow: false) }?.checked, false)
      let checked = items(set).filter { if case .wakeTime = $0.action { $0.checked } else { false } }.map(\.action)
      equal(checked, [.wakeTime("09:00", tomorrow: true), .wakeTime("07:30", tomorrow: false)])
      equal(infos(set).last, "Next: Wake ramp at 8:40 am")
      // Tomorrow's steps are from the usual 7:30, not the 9:00 set, which joins them in order.
      equal(titles(setTop.entries), ["7:00 am", "8:00 am", "8:30 am", "9:00 am"])
      let nine = setTop.entries.compactMap { entry -> RoomEntry.Item? in if case .item(let i) = entry, i.title == "9:00 am" { i } else { nil } }
      equal(nine.map(\.checked), [true])
      equal(nine.first?.subtitle, nil)
      guard let setEvery = submenu("Every morning", in: set.entries) else { return expect(false, "no Every morning") }
      equal(setEvery.subtitle, "7:30 am")
      equal(titles(setEvery.entries), ["6:30 am", "7:00 am", "7:30 am", "8:00 am", "8:30 am"])
      equal(RoomMenu.wakeTimes(around: nil), ["07:00", "07:30", "08:00", "08:30", "09:00"])
      equal(RoomMenu.wakeTimes(around: "00:10").first, "00:00")
      equal(RoomMenu.wakeTimes(around: "12:00").last, "13:00")
      equal(RoomMenu.wakeTimes(around: "23:50"), ["21:30", "22:00", "22:30", "23:00", "23:30"])
      // A time off the half hours centers on the nearest one, so the list stays on them.
      equal(RoomMenu.wakeTimes(around: "07:10"), ["06:00", "06:30", "07:00", "07:30", "08:00"])
      equal(RoomMenu.wakeTimes(around: "07:20")[2], "07:30")
      // Set for every morning, 7:10 is in its list too, checked.
      let offSet = room("cli/status.json") { o in
        var w = o["wake_time"] as! [String: Any]
        w["every_morning"] = "07:10"
        w["source"] = "every_morning"
        w["at"] = "07:10"
        o["wake_time"] = w
      }
      guard let setList = submenu("Every morning", in: menu(.live(offSet)).entries) else { return expect(false, "no Every morning") }
      equal(titles(setList.entries), ["6:00 am", "6:30 am", "7:00 am", "7:10 am", "7:30 am", "8:00 am"])
      equal(items(menu(.live(offSet))).filter { $0.checked && $0.action == .wakeTime("07:10", tomorrow: false) }.count, 1)
      // Tomorrow's steps follow every morning's 7:10 too.
      equal(RoomMenu.tomorrowTimes(offSet.wakeTime!).map(\.at), ["06:40", "07:40", "08:10"])

      // A time set elsewhere (noah room wake at 5:45) centers its list, checked.
      let early = room("status-wake-time.json") { o in
        var w = o["wake_time"] as! [String: Any]
        w["every_morning"] = "05:45"
        w["tomorrow_only"] = NSNull()
        w["source"] = "every_morning"
        w["at"] = "05:45"
        o["wake_time"] = w
      }
      let em = menu(.live(early))
      equal(submenu("Wake-up time", in: em.entries)?.subtitle, "5:45 am every morning")
      guard let list = submenu("Every morning", in: em.entries) else { return expect(false, "no Every morning") }
      equal(titles(list.entries), ["5:00 am", "5:30 am", "5:45 am", "6:00 am", "6:30 am", "7:00 am"])
      equal(items(em).filter { $0.checked && $0.action == .wakeTime("05:45", tomorrow: false) }.count, 1)
      // One the list can't reach is added, in order.
      let late = room("status-wake-time.json") { o in
        var w = o["wake_time"] as! [String: Any]
        w["every_morning"] = "23:50"
        o["wake_time"] = w
      }
      guard let lateList = submenu("Every morning", in: menu(.live(late)).entries) else { return expect(false, "no Every morning") }
      equal(titles(lateList.entries).count, 6)
      equal(titles(lateList.entries).last, "11:50 pm")
      // Steps that would leave the day are left out: 11:50 pm can only be half an hour earlier.
      equal(RoomMenu.tomorrowTimes(late.wakeTime!).map(\.at), ["09:00", "23:20"])
      // No wake time anywhere: tomorrow offers 7, 8 and 9 am, with no words under them.
      let none = room("cli/status.json") { o in
        var w = o["wake_time"] as! [String: Any]
        w["at"] = NSNull()
        w["sleep_schedule"] = NSNull()
        o["wake_time"] = w
      }
      let nm = menu(.live(none))
      equal(submenu("Wake-up time", in: nm.entries)?.subtitle, "No wake time in the sleep schedule")
      equal(items(nm).first { $0.action == .wakeTime(nil, tomorrow: false) }?.subtitle, nil)
      equal(RoomMenu.tomorrowTimes(none.wakeTime!).map(\.at), ["07:00", "08:00", "09:00"])
      expect(RoomMenu.tomorrowTimes(none.wakeTime!).allSatisfy { $0.words == nil }, "no steps from no time")
      // Where the picker starts: the time set for that choice, else the next wake time, else 8:00.
      equal(RoomMenu.pickerStart(room("status-wake-time.json").wakeTime, tomorrow: true), "09:00")
      equal(RoomMenu.pickerStart(room("status-wake-time.json").wakeTime, tomorrow: false), "07:30")
      equal(RoomMenu.pickerStart(auto.wakeTime, tomorrow: false), "08:00")
      equal(RoomMenu.pickerStart(none.wakeTime, tomorrow: true), "08:00")
      equal(RoomMenu.pickerStart(nil, tomorrow: true), "08:00")
      // An older room service has no setting: no submenu.
      let old = room("cli/status.json") { o in o.removeValue(forKey: "wake_time") }
      expect(!topTitles(menu(.live(old))).contains("Wake-up time >"), "no submenu without the setting")
      equal(RoomAction.wakeTime("07:30", tomorrow: false).command, ["wake", "at", "07:30"])
      equal(RoomAction.wakeTime("09:00", tomorrow: true).command, ["wake", "at", "09:00", "--tomorrow"])
      equal(RoomAction.wakeTime(nil, tomorrow: false).command, ["wake", "at", "auto"])
      // The picker is the app's own: no command until it has a time.
      equal(RoomAction.pickWakeTime(tomorrow: true).command, nil)
      equal(RoomReport.of(.pickWakeTime(tomorrow: false), .ok(Data()), room: nil), RoomReport())
    }

    await test("the keyboard: its mode and brightness, q1-light's modes with the one showing checked, and brightness steps") {
      let m = menu(.live(room("cli/status.json")))
      guard let top = submenu("Keyboard", in: m.entries) else { return expect(false, "no Keyboard submenu") }
      equal(top.subtitle, "Press at 52%")
      let titles = top.entries.map { entry -> String in
        switch entry {
        case .item(let item): item.checked ? "[x] \(item.title)" : item.title
        case .separator: "-"
        default: "?"
        }
      }
      equal(titles, ["Chill", "[x] Press", "Ripple", "Rainbow", "Rings", "Pinwheel", "Off", "-", "25%", "50%", "75%", "100%"])
      equal(items(m).first { $0.title == "Rings" }?.action, .keyboardMode("rings"))
      expect(items(m).filter { if case .keyboardBrightness = $0.action { $0.enabled } else { false } }.count == 4, "brightness steps enabled while lit")
      // The list is q1-light's, whatever it holds.
      let more = room("cli/status.json") { o in
        var k = o["keyboard"] as! [String: Any]
        k["modes"] = [["name": "press", "about": "x"], ["name": "aurora", "about": "y"], ["name": "off", "about": "z"]]
        k["brightness"] = 75
        o["keyboard"] = k
      }
      let mm = menu(.live(more))
      equal(submenu("Keyboard", in: mm.entries)?.subtitle, "Press at 75%")
      equal(items(mm).filter { if case .keyboardMode = $0.action { true } else { false } }.map(\.title), ["Press", "Aurora", "Off"])
      equal(items(mm).filter { $0.checked && $0.action == .keyboardBrightness(75) }.count, 1)
      // Off: no brightness to pick. Its own effect: no mode checked.
      let off = menu(.live(room("status-sleep.json")))
      equal(submenu("Keyboard", in: off.entries)?.subtitle, "Off")
      expect(items(off).filter { if case .keyboardBrightness = $0.action { $0.enabled } else { false } }.isEmpty, "no brightness while off")
      equal(items(off).first { $0.checked && $0.action == .keyboardMode("off") }?.title, "Off")
      let own = room("cli/status.json") { o in
        var k = o["keyboard"] as! [String: Any]
        k["mode"] = NSNull()
        k["brightness"] = 40
        o["keyboard"] = k
      }
      equal(submenu("Keyboard", in: menu(.live(own)).entries)?.subtitle, "Its own effect at 40%")
      expect(items(menu(.live(own))).filter { if case .keyboardMode = $0.action { $0.checked } else { false } }.isEmpty, "no mode checked")
      // Unplugged: one line, no submenu. Not set up, or an older room service: nothing.
      let unplugged = menu(.live(room("status-keyboard-unplugged.json")))
      expect(topTitles(unplugged).contains("i:Keyboard unplugged"), "the unplugged line")
      expect(!topTitles(unplugged).contains("Keyboard >"), "no submenu while unplugged")
      expect(!words(menu(.live(room("status-keyboard-not-set-up.json")))).contains { $0.hasPrefix("Keyboard") }, "nothing until set up")
      let old = room("cli/status.json") { o in o.removeValue(forKey: "keyboard") }
      expect(!words(menu(.live(old))).contains { $0.hasPrefix("Keyboard") }, "nothing from an older room service")
      // Nothing to click while the room service is down.
      expect(items(menu(.down)).allSatisfy { if case .keyboardMode = $0.action { false } else { true } }, "no keyboard while down")
      equal(RoomAction.keyboardMode("press").command, ["keyboard", "press"])
      equal(RoomAction.keyboardBrightness(50).command, ["keyboard", "brightness", "50"])
    }

    await test("a hands-off pause says why, and offers Resume") {
      let m = menu(.live(room("status-paused-hands-off.json")))
      equal(infos(m).first, "Paused until 9:40 pm, because I set the bars to rose")
      expect(topTitles(m).contains("Resume automations"), "Resume is offered")
      expect(!topTitles(m).contains("Pause automations for an hour"), "Pause isn't")
    }

    await test("a pause by hand says so") {
      equal(infos(menu(.live(room("status-paused-by-hand.json")))).first, "Paused by hand until 9:41 pm")
      let untilMode = room("status-paused-by-hand.json") { o in
        o["paused"] = ["until": "2030-01-16T08:41:10-05:00", "until_mode": "evening", "level": 2, "by": "by_hand",
                       "why": "paused by hand from the menu bar", "via": "menubar", "since": "2030-01-15T20:41:10-05:00"]
      }
      equal(infos(menu(.live(untilMode))).first, "Paused by hand until Evening")
      let overnight = room("status-paused-hands-off.json") { o in
        var p = o["paused"] as! [String: Any]
        p["until"] = "2030-01-16T01:10:00-05:00"
        o["paused"] = p
      }
      equal(infos(menu(.live(overnight))).first, "Paused until 1:10 am tomorrow, because I set the bars to rose")
    }

    await test("the next line is the first boundary still ahead") {
      let r = room("cli/status.json")
      equal(RoomMenu.nextLine(r, now: at("2030-01-15T22:30:00-05:00"), zone: zone), "Next: Wind down at 11:30 pm")
      equal(RoomMenu.nextLine(r, now: at("2030-01-15T23:59:00-05:00"), zone: zone), "Next: Last call at 12:00 am tomorrow")
      equal(RoomMenu.nextLine(r, now: at("2030-01-16T00:20:00-05:00"), zone: zone), "Next: Wake ramp at 7:40 am")
      equal(RoomMenu.nextLine(r, now: at("2030-01-16T08:00:00-05:00"), zone: zone), nil)
      let skipped = room("cli/status.json") { o in
        o["next"] = ["events": [["kind": "wake_ramp", "at": "2030-01-16T07:40:00-05:00", "state": "skipped"],
                                ["kind": "pause_ends", "at": "2030-01-16T07:00:00-05:00"],
                                ["kind": "wake", "at": "2030-01-16T08:00:00-05:00"]]]
      }
      equal(RoomMenu.nextLine(skipped, now: at("2030-01-16T00:20:00-05:00"), zone: zone), "Next: Wake at 8:00 am")
    }

    await test("in the room but away from the desk, and an unknown mode") {
      let r = room("cli/status.json") { o in
        o["desk"] = ["at_desk": false, "why": "idle"]
        o["mode"] = ["current": NSNull()]
        o["sensor"] = NSNull()
      }
      let m = menu(.live(r))
      equal(m.header, "Room")
      equal(infos(m).first, "Automations on · in the room")
    }

    await test("the shared status fixtures: away, asleep, a stale bridge, the Halo on") {
      let away = menu(.live(room("status-away.json")), now: "2030-01-18T12:00:00-05:00")
      equal(away.header, "Room · Away · 67.3°F")
      equal(infos(away), ["Automations on"])
      // Leaving put the room in away mode: Leaving is checked, not Room off, though both ran the away scene.
      equal(items(away).first { $0.action == .roomOff }?.checked, false)
      equal(items(away).first { $0.action == .leaving }?.checked, true)
      let off = room("status-away.json") { o in o["mode"] = ["current": "evening"] }
      equal(items(menu(.live(off), now: "2030-01-18T12:00:00-05:00")).first { $0.action == .roomOff }?.checked, true)
      equal(items(menu(.live(off), now: "2030-01-18T12:00:00-05:00")).first { $0.action == .leaving }?.checked, false)
      equal(RoomIcon.of(.live(room("status-away.json")), palette: [:]), .plain)

      let sleep = menu(.live(room("status-sleep.json")), now: "2030-01-16T01:00:00-05:00")
      equal(sleep.header, "Room · Sleep · 69.1°F")
      equal(infos(sleep), ["Automations on · in the room", "Next: Wake ramp at 7:40 am"])
      equal(sceneChecks(sleep), ["Lights out"])

      let stale = menu(.live(room("status-bridge-stale.json")))
      equal(infos(stale).prefix(2), [
        "Automations on · at the desk", "The Hue Bridge hasn't answered since 8:41 pm, so the room shows its last read.",
      ])

      let halo = menu(.live(room("status-halo-on.json")))
      equal(sceneChecks(halo), ["Focus", "Focus"])
    }

    await test("notices show under the state line") {
      let r = room("cli/status.json") { o in
        o["notices"] = [["key": "light_service_down", "text": "The light service isn't running"]]
      }
      equal(infos(menu(.live(r))).prefix(2), ["Automations on · at the desk", "The light service isn't running"])
    }

    await test("exit 4: Room service isn't running, every action disabled") {
      let m = menu(.down)
      equal(m.header, "Room")
      equal(infos(m), ["Room service isn't running"])
      expect(items(m).filter { $0.action != .openPage }.allSatisfy { !$0.enabled }, "actions are disabled")
      expect(items(m).first { $0.action == .openPage }?.enabled == true, "the page still opens")
      equal(items(menu(.down, page: false)).first { $0.action == .openPage }?.enabled, false)
    }

    await test("reconnecting: no old data passed off as live") {
      let m = menu(.reconnecting)
      equal(m.header, "Room")
      equal(infos(m), ["Reconnecting to the room service"])
      expect(items(m).filter { $0.action != .openPage }.allSatisfy { !$0.enabled }, "actions are disabled")
      equal(RoomIcon.of(.reconnecting, palette: [:]), .plain)
    }

    await test("the hotkeys and scene colors wait for noah room to exist") {
      expect(!RoomState.checking.cliExists && !RoomState.unavailable(RoomCLI.notInstalled).cliExists, "no CLI yet")
      expect(RoomState.down.cliExists && RoomState.reconnecting.cliExists && RoomState.failed(.watch).cliExists, "CLI there")
      expect(RoomState.live(room("cli/status.json")).cliExists, "live")
    }

    await test("no noah room yet, and still checking") {
      let m = menu(.unavailable(RoomCLI.notInstalled))
      equal(infos(m), ["noah room isn't installed yet"])
      expect(items(m).filter { $0.action != .openPage }.allSatisfy { !$0.enabled }, "actions are disabled")
      equal(infos(menu(.checking)), ["Checking"])
    }

    await test("the Halo is never in the menu") {
      let statuses = try FileManager.default.contentsOfDirectory(atPath: fixtures.path).filter { $0.hasPrefix("status-") } + ["cli/status.json"]
      expect(statuses.count == 13, "\(statuses.count) status fixtures")
      for path in statuses {
        let all = words(menu(.live(room(path))))
        expect(!all.contains { $0.localizedCaseInsensitiveContains("halo") }, "\(path) shows the Halo")
      }
      let notice = room("cli/status.json") { o in
        o["notices"] = [["key": "halo_service_down", "text": "The Halo service isn't answering", "data_classes": []],
                        ["key": "battery_low", "text": "The motion sensor's battery is at 12%", "data_classes": []]]
      }
      let shown = words(menu(.live(notice)))
      expect(!shown.contains { $0.localizedCaseInsensitiveContains("halo") }, "the Halo notice shows: \(shown)")
      expect(shown.contains("The motion sensor's battery is at 12%"), "other notices still show")
      for state in [RoomState.down, .checking, .unavailable(RoomCLI.notInstalled)] {
        expect(!words(menu(state)).contains { $0.localizedCaseInsensitiveContains("halo") }, "\(state) shows the Halo")
      }
    }

    await test("menu copy has no dashes standing in for punctuation") {
      for path in ["cli/status.json", "status-paused-hands-off.json"] {
        for w in words(menu(.live(room(path)))) {
          expect(!w.contains("—") && !w.contains(" - ") && !w.contains("--"), "dash in \(w)")
        }
      }
    }
  }

  func iconTests() async {
    let scenes = RoomScenes.decode(try! Data(contentsOf: tests.appending(path: "scenes-public.json")))!

    await test("the moon takes the bars' color") {
      equal(RoomIcon.of(.live(room("cli/status.json")), palette: scenes.palette), .tinted("#c4a7e7"))
      // Without the export's palette, from the bars' xy: still a lilac, bluer than it is green.
      guard case .tinted(let hex) = RoomIcon.of(.live(room("cli/status.json")), palette: [:]) else {
        return expect(false, "not tinted")
      }
      let v = Int(hex.dropFirst(), radix: 16)!
      expect((v & 0xFF) > ((v >> 8) & 0xFF), "\(hex) is bluer than green")
    }

    await test("the moon fills with amber during wind down") {
      let r = room("cli/status.json") { o in o["mode"] = ["current": "wind_down"] }
      equal(RoomIcon.of(.live(r), palette: scenes.palette), .windDown)
      equal(Room.amber, "#f6c177")
    }

    await test("bars off or unreachable leave the moon plain") {
      let off = room("cli/status.json") { o in
        o["lights"] = (o["lights"] as! [[String: Any]]).map { var l = $0; l["on"] = false; return l }
      }
      equal(RoomIcon.of(.live(off), palette: scenes.palette), .plain)
      let unreachable = room("cli/status.json") { o in
        o["lights"] = [
          ["key": "bar-left", "on": true, "reachable": false, "colormode": "xy", "xy": [0.2875, 0.2024], "color_name": "lilac"],
          ["key": "bar-right", "on": true, "reachable": true, "colormode": "xy", "xy": [0.4553, 0.3353], "color_name": "rose"],
        ]
      }
      equal(RoomIcon.of(.live(unreachable), palette: scenes.palette), .tinted("#ea9a97"))
      equal(RoomIcon.of(.down, palette: scenes.palette), .plain)
      equal(RoomIcon.of(.checking, palette: scenes.palette), .plain)
    }

    await test("a pale moon on a light menu bar stays the plain moon") {
      @MainActor func bars(_ name: String, _ xy: [Double]) -> RoomNow {
        room("cli/status.json") { o in
          o["lights"] = [["key": "bar-left", "on": true, "reachable": true, "colormode": "xy", "xy": xy, "color_name": name]]
        }
      }
      let cool = bars("cool white", [0.3324, 0.3474]), warm = bars("warm white", [0.4578, 0.4101])
      let lilac = bars("lilac", [0.2875, 0.2024])
      equal(RoomIcon.of(.live(cool), palette: scenes.palette, lightMenuBar: true), .plain)
      equal(RoomIcon.of(.live(warm), palette: scenes.palette, lightMenuBar: true), .plain)
      equal(RoomIcon.of(.live(lilac), palette: scenes.palette, lightMenuBar: true), .tinted("#c4a7e7"))
      equal(RoomIcon.of(.live(cool), palette: scenes.palette, lightMenuBar: false), .tinted("#f2f1ff"))
      expect(Color.luminance("#ffffff") > 0.99 && Color.luminance("#000000") < 0.01, "luminance ends")
    }

    await test("a bar in color temperature mode shows that warmth") {
      let ct = room("cli/status.json") { o in
        o["lights"] = [["key": "bar-left", "on": true, "reachable": true, "colormode": "ct", "ct": 370, "kelvin": 2700, "color_name": NSNull()]]
      }
      equal(RoomIcon.of(.live(ct), palette: [:]), .tinted(Color.kelvin(2700)))
      let warm = Int(Color.kelvin(2700).dropFirst(), radix: 16)!
      expect((warm >> 16) & 0xFF == 0xFF && (warm & 0xFF) < 0xC0, "2700 K is warm: \(Color.kelvin(2700))")
    }

    await test("scene dots come from the public export") {
      equal(scenes.palette["lilac"], "#c4a7e7")
      equal(scenes.dots["lilac-moon"], ["#c4a7e7", "#ea9a97"])
      equal(scenes.dots["focus"], ["#f2f1ff"])
      equal(scenes.dots["lights-out"], [])
      equal(scenes.dots["fan-only"], [Color.kelvin(2700)])
      equal(RoomScenes.decode(Data("{}".utf8)), nil)
    }
  }

  func outcomeTests() async {
    func outcome(_ code: Int32, _ out: String = "", _ err: String = "") -> RoomOutcome {
      RoomCLI.outcome(code: code, stdout: Data(out.utf8), stderr: Data(err.utf8), command: "scene")
    }

    await test("exit codes: 0 done, 1 failed, 2 usage, 3 refused, 4 down") {
      equal(outcome(0, "{}"), .ok(Data("{}".utf8)))
      // Plain stderr never reaches the menu or an alert: a fixed sentence does, the line goes to the log.
      equal(outcome(1, "", "noah: the light service didn't answer\n"),
            .failed("noah room scene failed. The details are in ~/Library/Logs/noahs-mac.log."))
      equal(outcome(1, #"{"error":"the bridge refused","code":"bridge"}"#), .failed("the bridge refused"))
      equal(outcome(2, "", "usage:\n  noah status [--json]\n"),
            .usage("noah room scene failed. The details are in ~/Library/Logs/noahs-mac.log."))
      equal(outcome(3, #"{"error":"room.pause is draft","code":"policy"}"#), .refused("room.pause is draft"))
      equal(outcome(3, "", "noah: room.pause is draft in the policy\n"), .refused(nil))
      equal(outcome(4, String(decoding: data("cli/error-room-service-down.json"), as: UTF8.self)), .down)
      equal(outcome(4), .down)
      equal(outcome(1, #"{"error":"the room service isn't running","code":"room_service_down"}"#), .down)
      equal(outcome(9), .failed("noah room scene exited with 9"))
      equal(outcome(1, #"{"error":{"code":"x","message":"nested words"}}"#), .failed("nested words"))
    }

    await test("action reports") {
      let r = room("cli/status.json")
      equal(RoomReport.of(.scene("focus"), .ok(data("cli/scene.json")), room: r), RoomReport())
      equal(RoomReport.of(.leaving, .ok(data("cli/leaving.json")), room: r), RoomReport())
      equal(RoomReport.of(.bed, .ok(data("cli/bed.json")), room: r), RoomReport())
      equal(RoomReport.of(.pause, .ok(data("cli/pause.json")), room: r).paused?.value?.by, "by_hand")
      equal(RoomReport.of(.resume, .ok(data("cli/resume.json")), room: r), RoomReport(paused: .init(value: nil)))
      equal(RoomReport.of(.bed, .down, room: r).problems, ["The room service isn't running, so nothing changed."])
      equal(RoomReport.of(.pause, .refused("room.pause is draft"), room: r).problems, ["noah-os's policy said no: room.pause is draft"])
      equal(RoomReport.of(.pause, .refused(nil), room: r).problems, ["noah-os's policy said no."])
      equal(RoomReport.of(.leaving, .usage("x"), room: nil).problems, ["noah room isn't installed yet, so nothing changed."])
      let partial = #"{"ok":false,"scene":"lilac-moon","lights":{"bar-left":"failed","fan-far":"failed","fan-desk":"unreachable"},"halo":"failed"}"#
      equal(RoomReport.of(.scene("lilac-moon"), .ok(Data(partial.utf8)), room: r).problems,
            ["Lilac Moon didn't reach the Left bar or the Fan, far side."])
      let haloOnly = #"{"ok":true,"scene":"focus","lights":{"bar-left":"ok"},"halo":"failed"}"#
      equal(RoomReport.of(.scene("focus"), .ok(Data(haloOnly.utf8)), room: r).problems, [])
    }
  }

  func cliTests() async {
    await test("each action calls noah room with --json --client menubar") {
      for action in [RoomAction.scene("focus"), .roomOff, .leaving, .bed, .pause, .resume, .wakeLights(false), .wakeTime("07:30", tomorrow: false),
                     .wakeTime("09:00", tomorrow: true), .wakeTime(nil, tomorrow: false), .keyboardMode("chill"), .keyboardBrightness(25)] {
        guard case .ok = await cli.run(action.command!) else { return expect(false, "\(action) didn't run") }
      }
      _ = await cli.run(["status"])
      equal(calls, [
        "room scene focus --json --client menubar",
        "room scene away --json --client menubar",
        "room leaving --json --client menubar",
        "room bed --json --client menubar",
        "room pause --for 1h --json --client menubar",
        "room resume --json --client menubar",
        "room wake off --json --client menubar",
        "room wake at 07:30 --json --client menubar",
        "room wake at 09:00 --tomorrow --json --client menubar",
        "room wake at auto --json --client menubar",
        "room keyboard chill --json --client menubar",
        "room keyboard brightness 25 --json --client menubar",
        "room status --json --client menubar",
      ])
      // A keyboard change answers as the fixture and leaves nothing to report; unplugged, it says so.
      guard case .ok(let kb) = await cli.run(["keyboard", "chill"]) else { return expect(false, "no keyboard answer") }
      equal(kb, data("cli/keyboard.json"))
      equal(RoomReport.of(.keyboardMode("chill"), .ok(kb), room: nil), RoomReport())
      set("state", "unplugged")
      let gone = await cli.run(["keyboard", "press"])
      equal(RoomReport.of(.keyboardMode("press"), gone, room: nil).problems, ["the keyboard isn't connected"])
      set("state", "live")
      // The answer to a wake-up time change is the fixture's, and leaves nothing to report.
      guard case .ok(let out) = await cli.run(["wake", "at", "07:30"]) else { return expect(false, "no answer") }
      equal(out, data("cli/wake-time.json"))
      equal(RoomReport.of(.wakeTime("07:30", tomorrow: false), .ok(out), room: nil), RoomReport())
    }

    await test("the fake's answers are the fixtures, byte for byte") {
      guard case .ok(let out) = await cli.run(["scene", "focus"]) else { return expect(false, "no answer") }
      equal(out, data("cli/scene.json"))
    }

    await test("no noah-os at all") {
      let missing = RoomCLI(noah: scratch.appending(path: "nowhere/bin/noah"))
      guard case .missing(let why) = await missing.run(["status"]) else { return expect(false, "not missing") }
      expect(why.hasPrefix("noah-os isn't on this Mac ("), why)
    }

    await test("a noah-os from before noah room answers usage") {
      set("state", "old")
      guard case .usage = await cli.run(["status"]) else { return expect(false, "not usage") }
    }

    await test("a run that hangs is stopped") {
      set("state", "live")
      set("watch-hold", "30")
      let slow = RoomCLI(noah: fakeNoah, timeout: 1)
      let started = Date()
      // `watch` with --json stands in for any command that never answers.
      let outcome = await slow.run(["watch"])
      expect(Date().timeIntervalSince(started) < 5, "stopped in time")
      equal(outcome, .failed("noah room watch didn't answer in 1 s"))
    }

    await test("the public export") {
      set("export", tests.appending(path: "scenes-public.json").path)
      guard case .ok(let out) = await cli.export() else { return expect(false, "no export") }
      equal(RoomScenes.decode(out)?.dots["focus"], ["#f2f1ff"])
      equal(calls, ["room export --public"])
    }
  }

  /// noah-os on another Mac, through Tests/fake-ssh: the same calls, ssh's failures in words, and
  /// noah on the host stopping when the app's end of the link closes.
  var remote: RoomCLI {
    let env = ProcessInfo.processInfo.environment
    return RoomCLI(noah: fakeNoah, host: "studio", timeout: 10, ssh: URL(fileURLWithPath: env["FAKE_SSH"]!))
  }

  func remoteTests() async {
    await test("a remote run reaches the host with the same arguments") {
      guard case .ok(let out) = await remote.run(["status"]) else { return expect(false, "no answer") }
      equal(out, data("cli/status.json"))
      equal(calls, ["room status --json --client menubar"])
      equal((try? String(contentsOf: control.appending(path: "ssh-host"), encoding: .utf8)) ?? "", "studio\n")
    }

    await test("a remote run keeps each argument whole, quotes and spaces included") {
      _ = await remote.run(["scene", "it's a $HOME `x` scene"])
      equal(calls, ["room scene it's a $HOME `x` scene --json --client menubar"])
    }

    await test("a remote run keeps noah's exit codes") {
      set("state", "refused")
      equal(await remote.run(["scene", "focus"]), .refused("room.scene is not auto in the policy"))
      set("state", "down")
      equal(await remote.run(["status"]), .down)
    }

    await test("an unreachable host") {
      set("ssh-down", "")
      equal(await remote.run(["status"]), .missing("Can't reach studio over ssh"))
      equal(calls, [])
    }

    await test("a host without noah-os") {
      let env = ProcessInfo.processInfo.environment
      setenv("FAKE_SSH_HOME", scratch.appending(path: "empty-home").path, 1)
      defer { setenv("FAKE_SSH_HOME", env["FAKE_SSH_HOME"]!, 1) }
      equal(await remote.run(["status"]), .missing("noah-os isn't on studio"))
    }

    await test("a remote watch's lines arrive, and stopping it stops noah on the host") {
      set("watch", fixtures.appending(path: "cli/status.json").path)
      set("watch-hold", "30")
      let lines = Lines()
      let child = try remote.watch { lines.add($0) }
      expect(await until { lines.count == 1 && watchPid != nil }, "a line and a watch")
      guard let pid = watchPid else { return }
      expect(alive(pid), "noah's watch runs")
      child.terminate()
      _ = await child.finished()
      expect(await until(3) { !alive(pid) }, "noah's watch \(pid) is gone")
    }

    await test("a remote run that hangs is stopped, and noah on the host with it") {
      set("watch-hold", "30")
      // Long enough for the fake host's zsh and noah to start on a loaded Mac (at 1 s, a load
      // average near 200 killed ssh before noah ran, leaving no pid to check).
      var slow = remote
      slow.timeout = 3
      let outcome = await slow.run(["watch"])
      equal(outcome, .failed("noah room watch didn't answer in 3 s"))
      guard let pid = watchPid else { return expect(false, "no watch pid") }
      expect(await until(3) { !alive(pid) }, "noah's watch \(pid) is gone")
    }
  }

  func feedTests() async {
    func feed() -> RoomFeed { RoomFeed(cli: cli, backoff: [0.05, 0.1, 0.2], settled: 0.3) }

    await test("status, then each watch line, live") {
      set("watch", fixtures.appending(path: "status-paused-by-hand.json").path)
      set("watch-hold", "2")
      let f = feed()
      f.start()
      expect(await until { f.state.now?.paused?.by == "by_hand" }, "the watch line arrived")
      equal(calls.prefix(2), ["room status --json --client menubar", "room watch --client menubar"])
      f.stop()
    }

    await test("a watch line older than what's shown is dropped") {
      let old = scratch.appending(path: "old.json")
      let newer = scratch.appending(path: "newer.json")
      try JSONSerialization.data(withJSONObject: patched("status-paused-hands-off.json") { $0["version"] = 700 }).write(to: old)
      try JSONSerialization.data(withJSONObject: patched("status-paused-by-hand.json") { $0["version"] = 900 }).write(to: newer)
      set("watch", "\(old.path)\n\(newer.path)\n")
      set("watch-hold", "2")
      let f = feed()
      var seen: [String?] = []
      f.onChange = { seen.append(f.state.now?.paused?.by) }
      f.start()
      expect(await until { f.state.now?.paused?.by == "by_hand" }, "the newer line arrived")
      expect(!seen.contains("hands_off"), "the older line never showed: \(seen)")
      f.stop()
    }

    await test("the watch is started again when it exits") {
      set("watch-exit", "0")
      let f = feed()
      var seen: [RoomState] = []
      f.onChange = { seen.append(f.state) }
      f.start()
      expect(await until { calls.filter { $0.hasPrefix("room watch") }.count >= 3 }, "restarted: \(calls)")
      // Between a watch's exit and the next status, the menu doesn't pass old data off as live.
      expect(seen.contains(.reconnecting), "reconnecting shown: \(seen.map(Self.name))")
      expect(seen.contains { $0.now != nil }, "live again")
      f.stop()
    }

    await test("status works but watch exits 2: watch failed, not a missing CLI") {
      set("watch-exit", "2")
      let f = feed()
      var seen: [RoomState] = []
      f.onChange = { seen.append(f.state) }
      f.start()
      // The feed keeps cycling live, then watch failed: every state it showed counts, not one read.
      expect(await until { seen.filter { $0 == .failed(.watch) }.count >= 2 }, "watch failed twice: \(seen.map(Self.name))")
      f.stop()
      expect(!seen.contains { if case .unavailable = $0 { true } else { false } }, "never not installed: \(seen.map(Self.name))")
      equal(infos(menu(.failed(.watch))), ["Lost the room's live updates, trying again"])
    }

    await test("status failing on stderr shows a fixed sentence, not the stderr") {
      set("state", "failed")
      let f = feed()
      f.start()
      expect(await until { f.state == .failed(.status) }, "status failed: \(f.state)")
      let m = menu(f.state)
      equal(infos(m), ["Couldn't read the room, trying again"])
      expect(!words(m).contains { $0.contains("light service") }, "no stderr in the menu")
      expect(items(m).filter { $0.action != .openPage }.allSatisfy { !$0.enabled }, "actions are disabled")
      f.stop()
    }

    await test("watch exiting 4 shows the service down, and it comes back") {
      set("watch-exit", "4")
      let f = feed()
      f.start()
      expect(await until { f.state == .down }, "down")
      set("state", "down")
      try? await Task.sleep(for: .milliseconds(300))
      equal(f.state, .down)
      set("state", "live")
      set("watch-exit", "0")
      set("watch-hold", "5")
      f.poke()
      expect(await until(2) { f.state.now != nil }, "live again")
      f.stop()
    }

    await test("failures in a row wait longer each time") {
      set("state", "down")
      let f = RoomFeed(cli: cli, backoff: [0.05, 0.4, 5], settled: 60)
      f.start()
      try? await Task.sleep(for: .milliseconds(900))
      let n = calls.count
      expect(n >= 2 && n <= 3, "\(n) calls in 0.9 s")
      equal(f.state, .down)
      f.stop()
    }

    await test("no noah room yet: the menu says so") {
      set("state", "old")
      let f = feed()
      f.start()
      expect(await until { f.state == .unavailable(RoomCLI.notInstalled) }, "unavailable: \(f.state)")
      f.stop()
      let none = RoomFeed(cli: RoomCLI(noah: scratch.appending(path: "nowhere/bin/noah")), backoff: [5])
      none.start()
      expect(await until { if case .unavailable(let w) = none.state { w.hasPrefix("noah-os isn't on this Mac") } else { false } },
             "missing: \(none.state)")
      none.stop()
    }

    await test("pause and resume show at once; a scene with a failed light says which") {
      set("watch-hold", "5")
      let f = feed()
      f.start()
      expect(await until { f.state.now != nil }, "live")
      equal(await f.perform(.pause), [])
      equal(f.state.now?.paused?.by, "by_hand")
      equal(await f.perform(.resume), [])
      equal(f.state.now?.paused, nil)
      set("state", "partial")
      equal(await f.perform(.scene("focus")), ["Focus didn't reach the Fan, desk side."])
      set("state", "unreachable")
      equal(await f.perform(.scene("focus")), [])
      set("state", "refused")
      equal(await f.perform(.scene("focus")), ["noah-os's policy said no: room.scene is not auto in the policy"])
      set("state", "failed")
      equal(await f.perform(.leaving), ["noah room leaving failed. The details are in ~/Library/Logs/noahs-mac.log."])
      set("state", "down")
      equal(await f.perform(.bed), ["The room service isn't running, so nothing changed."])
      equal(f.state, .down)
      equal(await f.perform(.openPage), [])
      f.stop()
    }

    await test("an action that works while the menu shows the service down asks again at once") {
      set("state", "down")
      let f = RoomFeed(cli: cli, backoff: [30], settled: 60)
      f.start()
      expect(await until { f.state == .down }, "down")
      set("state", "live")
      set("watch-hold", "5")
      equal(await f.perform(.scene("focus")), [])
      expect(await until(2) { f.state.now != nil }, "live without waiting out the 30 s")
      f.stop()
    }

    await test("every room action survives its noahsmac:// link") {
      let actions: [RoomAction] = [
        .scene("focus"), .scene("lilac-moon"), .roomOff, .leaving, .bed, .pause, .resume,
        .wakeLights(true), .wakeLights(false), .wakeTime("06:45", tomorrow: false),
        .wakeTime("05:30", tomorrow: true), .wakeTime(nil, tomorrow: false), .pickWakeTime(tomorrow: true),
        .pickWakeTime(tomorrow: false), .scene("party"), .keyboardMode("press"),
        .keyboardBrightness(75), .openPage,
      ]
      for action in actions {
        let item = URLComponents(string: action.link)?.queryItems?.first { $0.name == "do" }
        equal(item?.value.flatMap(RoomAction.init(value:)), action)
      }
      expect(RoomAction(value: "scene:") == nil, "a scene with no name is no action")
      expect(RoomAction(value: "keyboard-brightness:loud") == nil, "a brightness must be a number")
      expect(RoomAction(value: "wake-time-pick:someday") == nil, "a picker is for tomorrow or every morning")
      expect(RoomAction(value: "rm -rf") == nil, "anything else is no action")
    }

    await test("stopping ends the watch child") {
      set("watch-hold", "30")
      let f = feed()
      f.start()
      expect(await until { watchPid != nil }, "watching")
      guard let pid = watchPid else { return }
      expect(alive(pid), "the watch child runs")
      f.stop()
      expect(await until(3) { !alive(pid) }, "the watch child \(pid) is gone")
    }

    await test("a SIGTERM to the app ends its watch child too") {
      set("watch-hold", "30")
      let app = Process()
      app.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
      app.environment = ProcessInfo.processInfo.environment.merging(["ROOM_HARNESS": "1"]) { $1 }
      try app.run()
      var pid: Int32?
      // Whatever happens below, neither process outlives the test (and holds the gate).
      defer {
        if let pid, alive(pid) { kill(pid, SIGKILL) }
        if app.isRunning {
          kill(app.processIdentifier, SIGKILL)
          app.waitUntilExit()
        }
      }
      expect(await until { watchPid != nil }, "watching")
      pid = watchPid
      guard let pid else { return }
      expect(alive(pid), "the watch child runs")
      kill(app.processIdentifier, SIGTERM)
      guard await until(3, { !app.isRunning }) else {
        kill(app.processIdentifier, SIGKILL)
        app.waitUntilExit()
        return expect(false, "the app didn't exit on SIGTERM")
      }
      equal(app.terminationReason, .uncaughtSignal)
      equal(app.terminationStatus, SIGTERM)
      expect(await until(3) { !alive(pid) }, "the watch child \(pid) is gone")
    }
  }

  static func name(_ s: RoomState) -> String {
    switch s {
    case .live: "live"
    default: "\(s)"
    }
  }

  func patched(_ path: String, _ change: (inout [String: Any]) -> Void) -> [String: Any] {
    var object = try! JSONSerialization.jsonObject(with: data(path)) as! [String: Any]
    change(&object)
    return object
  }
}

/// Lines from a child, collected across threads.
final class Lines: @unchecked Sendable {
  private let lock = NSLock()
  private var lines: [String] = []
  func add(_ line: String) { lock.withLock { lines.append(line) } }
  var count: Int { lock.withLock { lines.count } }
}
