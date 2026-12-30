// The connected displays, for build.sh.
//
//   swift displays.swift sizes        each display's size in pixels, one "W H" per line
//   swift displays.swift set <dir>    give each display the wallpaper built for its size
//   swift displays.swift fixed <file> give every display this one picture
//   swift displays.swift row          the displays left to right, one "W H" per line, when they
//                                     stand side by side at one height (nothing otherwise)
//   swift displays.swift span <dir> <key>  give the displays, left to right, the slices of the
//                                     panorama built for that row (lilac-moon-span-<key>-<i>.heic)
//
// macOS keeps a wallpaper per display, so a display set here keeps its own picture when it is
// unplugged and plugged in again.
import AppKit

func pixels(_ screen: NSScreen) -> (Int, Int) {
  let mode = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
    .flatMap { CGDisplayCopyDisplayMode($0) }
  if let mode { return (mode.pixelWidth, mode.pixelHeight) }
  let s = screen.backingScaleFactor
  return (Int(screen.frame.width * s), Int(screen.frame.height * s))
}

// The displays left to right, when they sit in one row: tops level, each starting where the one
// before ends, one pixel height. A panorama spans only such a row.
func row() -> [NSScreen]? {
  let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
  guard screens.count > 1 else { return nil }
  for (a, b) in zip(screens, screens.dropFirst()) {
    if abs(a.frame.maxX - b.frame.minX) > 1 || abs(a.frame.maxY - b.frame.maxY) > 1 || pixels(a).1 != pixels(b).1 {
      return nil
    }
  }
  return screens
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "sizes":
  for line in Set(NSScreen.screens.map { pixels($0) }.map { "\($0.0) \($0.1)" }).sorted() { print(line) }
case "row":
  for screen in row() ?? [] { let (w, h) = pixels(screen); print("\(w) \(h)") }
case "span" where args.count == 4:
  guard let screens = row() else {
    FileHandle.standardError.write("the displays don't stand in one row\n".data(using: .utf8)!)
    exit(1)
  }
  var failed = false
  for (i, screen) in screens.enumerated() {
    let url = URL(fileURLWithPath: args[2]).appendingPathComponent("lilac-moon-span-\(args[3])-\(i + 1).heic")
    do {
      try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
      print("\(screen.localizedName): \(url.lastPathComponent)")
    } catch {
      FileHandle.standardError.write("\(screen.localizedName): \(error.localizedDescription)\n".data(using: .utf8)!)
      failed = true
    }
  }
  exit(failed ? 1 : 0)
case "set" where args.count == 3, "fixed" where args.count == 3:
  var failed = false
  for screen in NSScreen.screens {
    let (w, h) = pixels(screen)
    let url: URL
    if args[1] == "fixed" {
      url = URL(fileURLWithPath: args[2])
    } else {
      let name = (w, h) == (3024, 1964) ? "lilac-moon-dynamic.heic" : "lilac-moon-dynamic-\(w)x\(h).heic"
      url = URL(fileURLWithPath: args[2]).appendingPathComponent(name)
    }
    let name = url.lastPathComponent
    guard FileManager.default.fileExists(atPath: url.path) else {
      let fix = args[1] == "fixed" ? "" : "; run ./build.sh \(w) \(h)"
      FileHandle.standardError.write("\(screen.localizedName): no \(name)\(fix)\n".data(using: .utf8)!)
      failed = true
      continue
    }
    do {
      try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
      print("\(screen.localizedName): \(name)")
    } catch {
      FileHandle.standardError.write("\(screen.localizedName): \(error.localizedDescription)\n".data(using: .utf8)!)
      failed = true
    }
  }
  exit(failed ? 1 : 0)
default:
  FileHandle.standardError.write("usage: swift displays.swift sizes | set <dir> | fixed <file> | row | span <dir> <key>\n".data(using: .utf8)!)
  exit(2)
}
