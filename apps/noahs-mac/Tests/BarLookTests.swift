// The bar's look's tests (BarLook): what goes to bar-look and when the change is posted, with
// scripted probes and clock, plus the real probes' quiet answers on this Mac. Nothing here posts
// to Hammerspoon or writes the real file.
import Foundation

extension Tester {
  func barLookTests() async {
    final class World: @unchecked Sendable {
      var captured = false
      var band = true
      var away = false
      var posts = 0
      var bandReads = 0
    }
    func make(_ w: World) -> (BarLook, URL) {
      let file = scratch.appending(path: "bar-look-\(UUID().uuidString)")
      let look = BarLook(
        file: file, captured: { w.captured }, band: { w.bandReads += 1; return w.band },
        away: { w.away }, post: { w.posts += 1 })
      return (look, file)
    }
    let t0 = Date(timeIntervalSince1970: 2_000_000_000)

    await test("bar look: the first look is written and posted, a quiet one isn't, a change is at once") {
      let w = World()
      let (look, file) = make(w)
      equal(look.tick(now: t0), "0 1 2000000000\n")
      equal(try String(contentsOf: file, encoding: .utf8), "0 1 2000000000\n")
      equal(w.posts, 1)
      equal(look.tick(now: t0 + 0.25), nil)
      w.captured = true
      equal(look.tick(now: t0 + 0.5), "1 1 2000000000\n")
      equal(w.posts, 2)
      w.captured = false
      equal(look.tick(now: t0 + 0.75), "0 1 2000000000\n")
      equal(w.posts, 3)
    }

    await test("bar look: rewritten every 3 seconds unchanged, so Hammerspoon sees it's fresh, but not posted") {
      let w = World()
      let (look, _) = make(w)
      look.tick(now: t0)
      equal(look.tick(now: t0 + 2.75), nil)
      equal(look.tick(now: t0 + 3), "0 1 2000000003\n")
      equal(w.posts, 1)
    }

    await test("bar look: the window list for the band once a second, the capture every look") {
      let w = World()
      let (look, _) = make(w)
      for i in 0..<8 { look.tick(now: t0 + Double(i) * 0.25) }
      equal(w.bandReads, 2)
      w.band = false
      equal(look.tick(now: t0 + 2), "0 0 2000000002\n")
    }

    await test("bar look: nothing while the screens are away") {
      let w = World()
      w.away = true
      let (look, file) = make(w)
      equal(look.tick(now: t0), nil)
      expect(!FileManager.default.fileExists(atPath: file.path), "no file")
      equal(w.posts, 0)
    }

    await test("bar look: only screensharingd counts as a viewer") {
      expect(BarLook.isScreenSharingDaemon("screensharingd"), "screensharingd")
      for name in ["ScreenSharingSubscriber", "Screen Sharing", "screencapture", "ARDAgent", ""] {
        expect(!BarLook.isScreenSharingDaemon(name), name)
      }
      expect(BarLook.runningNames().contains("launchd"), "the process list is readable")
    }
  }
}
