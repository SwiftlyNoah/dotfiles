// The menu's tests: the rows the bar draws (MenuExport.swift) from the room fixtures and invented
// portal and wallpaper states, how menu.json is written, the native menu's shortcuts, the moon's
// event and the portal line. Nothing here reads this Mac's real wallpaper or portal.
import AppKit

extension Tester {
  func menuExportTests() async {
    let scenes = RoomScenes.decode(try! Data(contentsOf: tests.appending(path: "scenes-public.json")))!
    var portal = PortalStatus()
    portal.local = .up
    portal.tailscaleRunning = true
    portal.host = "example-host.tail0000.ts.net"
    let frames = [Frame(name: "Dawn", time: "06:00"), Frame(name: "Golden hour", time: "17:45")]
    func others(wallpaper: WallpaperChoice = .sun) -> [MenuRow] {
      MenuExport.otherRows(.init(portal: portal, wallpaper: wallpaper, frames: frames))
    }
    func rows(_ path: String) -> [MenuRow] {
      MenuExport.roomRows(menu(.live(room(path))), dots: scenes.dots) + others()
    }
    let fixtures = ["cli/status.json", "status-away.json", "status-sleep.json", "status-paused-by-hand.json",
                    "status-wake-time.json", "status-wake-lights-off.json", "status-keyboard-unplugged.json"]

    await test("the evening rows: groups flattened under their ids, links, hotkeys, and both of a scene's dots") {
      let r = rows("cli/status.json")
      equal(r.first, MenuRow(kind: "section", text: "Room · Evening · 70.5°F"))
      let focus = r.first { $0.text == "Focus" && $0.group == nil }
      equal(focus?.hotkey, "⌃⌥F")
      equal(focus?.link, "noahsmac://room?do=scene:focus")
      let more = r.first { $0.kind == "group" && $0.text == "More scenes" }
      equal(more?.id, "room.1")
      equal(r.filter { $0.group == "room.1" && $0.kind == "item" }.count, 13)
      equal(r.first { $0.text == "Lilac Moon" }?.dots, ["#c4a7e7", "#ea9a97"])
      // The scene showing is checked and keeps its dot.
      let lilac = MenuExport.roomRows(menu(.live(room("cli/status.json") { o in o["scene"] = ["last": "lilac-moon"] })), dots: scenes.dots)
        .first { $0.text == "Lilac Moon" }
      equal(lilac?.checked, true)
      equal(lilac?.dots, ["#c4a7e7", "#ea9a97"])
      // Groups nest: Every morning sits in Wake-up time.
      let wake = r.first { $0.kind == "group" && $0.text == "Wake-up time" }
      equal(r.first { $0.kind == "group" && $0.text == "Every morning" }?.group, wake?.id)
      expect(Set(r.compactMap(\.id)).count == r.compactMap(\.id).count, "group ids are unique")
    }

    await test("every row that does something opens a link the app handles") {
      let hosts: Set = ["room", "portal", "copy-link", "wallpaper"]
      for path in fixtures {
        for row in rows(path) + others(wallpaper: .frame(0)) where row.kind == "item" {
          guard let link = row.link, let url = URL(string: link), let host = url.host else {
            expect(false, "\(path): \(row.text) has no link")
            continue
          }
          expect(url.scheme == "noahsmac" && hosts.contains(host), "\(path): \(link)")
          let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
          if host == "room" { expect(value.flatMap(RoomAction.init(value:))?.link == link, "\(link) round trips") }
        }
      }
    }

    await test("the portal's rows, then the wallpaper as a group that says what it's doing") {
      func line(_ r: MenuRow) -> String { [r.text, r.subtitle].compactMap { $0 }.joined(separator: " · ") }
      let sun = others()
      equal(sun.filter { $0.group == nil }.map(line), [
        "Portal", "Running at example-host", "Open portal", "Copy link", "", "Wallpaper · Following the sun",
      ])
      expect(!sun.contains { $0.text.contains("AirDrop") || ($0.link ?? "").contains("airdrop") }, "no AirDrop rows")
      equal(sun.filter { $0.group == "wallpaper" }.map(line), ["Follow the sun", "", "Dawn · 6:00 am", "Golden hour · 5:45 pm"])
      equal(sun.first { $0.text == "Follow the sun" }?.checked, true)
      let held = others(wallpaper: .frame(1))
      equal(held.first { $0.id == "wallpaper" }.map(line), "Wallpaper · Holding Golden hour")
      equal(held.filter { $0.group == "wallpaper" }.map(\.checked), [false, false, false, true])
      equal(others(wallpaper: .other).first { $0.id == "wallpaper" }?.subtitle, nil)
      var down = portal
      down.tailscaleRunning = false
      let unreachable = MenuExport.otherRows(.init(portal: down))
      equal(unreachable.filter { $0.link?.contains("portal") == true || $0.link?.contains("copy-link") == true }.map(\.enabled), [false, false])
    }

    await test("every row is in sentence case and writes times one way, with no ellipsis and no CLI words") {
      for path in fixtures {
        for row in rows(path) + others(wallpaper: .frame(0)) {
          let words = [row.text, row.subtitle ?? ""].joined(separator: " ")
          expect(!words.contains("…"), "\(path): no ellipsis in \(words)")
          expect(!words.contains(" AM") && !words.contains(" PM") && !words.contains("\u{202F}"), "\(path): one time format in \(words)")
          expect(!words.contains("noah room"), "\(path): no command in \(words)")
          guard row.kind == "item" || row.kind == "group" else { continue }
          let later = row.text.split(separator: " ").dropFirst().filter { $0.first?.isUppercase == true }
          expect(later.allSatisfy { ["Moon", "I'm"].contains($0) }, "\(path): sentence case in \(row.text)")
        }
      }
    }

    await test("with any group open, one at each level as the bar opens them, the menu is under 900 px, so it fits a laptop") {
      // moon.lua's row heights; a separator draws 1 px.
      func height(_ r: MenuRow) -> Int {
        switch r.kind {
        case "section": 28
        case "info": 22
        case "separator": 1
        default: 26
        }
      }
      // As many times of day as the wallpaper has (wallpaper/frames.py).
      let twelve = (0..<12).map { Frame(name: "Frame \($0 + 1)", time: String(format: "%02d:00", $0 * 2)) }
      for path in fixtures {
        // With the fun scenes, so Party's row at the top counts.
        let r = MenuExport.roomRows(menu(.live(room(path)), scenes: funScenes.scenes), dots: funScenes.dots) + MenuExport.otherRows(
          .init(portal: portal, wallpaper: .frame(3), frames: twelve))
        let parents = Dictionary(r.compactMap { row in row.id.map { ($0, row.group) } }, uniquingKeysWith: { a, _ in a })
        func chain(_ id: String?) -> Set<String> {
          var open = Set<String>(), g = id
          while let id = g { open.insert(id); g = parents[id] ?? nil }
          return open
        }
        let tallest = ([nil] + r.compactMap(\.id)).map { id -> Int in
          let open = chain(id)
          return r.filter { $0.group.map(open.contains) ?? true }.map(height).reduce(0, +)
        }.max() ?? 0
        expect(tallest < 900, "\(path): \(tallest) px tall with its tallest group open")
      }
    }

    await test("menu.json is written when the rows change, the bar told each time, and never read back") {
      let url = scratch.appending(path: "menu-\(UUID().uuidString)/menu.json")
      var told = 0
      let file = MenuFile(url: url) { told += 1 }
      let first = rows("cli/status.json")
      file.publish(first)
      equal(told, 1)
      let written = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [[String: Any]]]
      equal(written?["rows"]?.count, first.count)
      equal(written?["rows"]?.first?["text"] as? String, "Room · Evening · 70.5°F")
      try FileManager.default.removeItem(at: url)
      file.publish(first)
      equal(told, 1)
      expect(!FileManager.default.fileExists(atPath: url.path), "unchanged rows aren't compared against the file")
      file.publish(first, force: true)
      equal(told, 2)
      expect(FileManager.default.fileExists(atPath: url.path), "force writes")
      file.publish(rows("status-away.json"))
      equal(told, 3)
      let nowhere = MenuFile(url: URL(fileURLWithPath: "/dev/null/menu.json")) { told += 1 }
      nowhere.publish(first)
      equal(told, 3)
    }

    await test("the native menu opens the portal with ⌘O and copies its link with ⌘C, and no other row has a key") {
      let items = RoomMenuItems.items(others(), target: NSObject(), selector: Selector(("openLink:")))
      let open = items.first { $0.title == "Open portal" }, copy = items.first { $0.title == "Copy link" }
      equal(open?.keyEquivalent, "o")
      equal(copy?.keyEquivalent, "c")
      equal(open?.keyEquivalentModifierMask, .command)
      equal(copy?.keyEquivalentModifierMask, .command)
      equal(open?.representedObject as? String, "noahsmac://portal")
      equal(copy?.representedObject as? String, "noahsmac://copy-link")
      let all = items + items.compactMap(\.submenu).flatMap(\.items)
      equal(all.filter { !$0.keyEquivalent.isEmpty }.map(\.title), ["Open portal", "Copy link"])
    }

    await test("the moon's event and the portal line") {
      equal(Bar.moonVariables(.tinted("#c4a7e7")), ["STATE=tinted", "COLOR=#c4a7e7"])
      equal(Bar.moonVariables(.windDown), ["STATE=wind_down", "COLOR="])
      equal(Bar.moonVariables(.plain), ["STATE=plain", "COLOR="])
      equal(PortalStatus().summary, "Checking")
      equal(portal.url?.absoluteString, "https://example-host.tail0000.ts.net/")
      var p = portal
      p.local = .down
      equal(p.summary, "Not responding on this Mac")
      p.remote = true
      p.tailscaleRunning = false
      equal(p.summary, "Tailscale is off, so example-host can't be reached")
      equal(p.url, nil)
    }
  }
}
