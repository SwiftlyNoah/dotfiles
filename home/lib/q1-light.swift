// q1-light: the Keychron Q1 Ultra 8K's backlight, set from this Mac over USB (home/bin/q1-light
// builds and runs this file). The keyboard runs Keychron's ZMK fork (github.com/Keychron/zmk,
// branch rtl8762g), whose raw HID channel (usage page 0xFF60, usage 0x61) speaks VIA's protocol:
// 32 byte reports, answered with the same header. What this sends, all from that source
// (app/src/launcher/launcher.c and launcher.h):
//
//   01                      protocol version (answers 00 0c)
//   a1                      firmware version, as ASCII ("v0.3.0-ZK Jul 10 2025 ...")
//   11                      layer count
//   04 L R C                keycode at layer L, row R, column C (answers ... hi lo)
//   05 L R C hi lo          set that keycode (the keyboard saves it to flash on its own)
//   08 03 V                 get RGB matrix value V: 01 brightness, 02 effect, 03 speed, 04 hue sat
//   07 03 V ...             set it (not saved: lost on unplugging)
//   09 03                   save the RGB matrix settings to flash
//   a2                      Keychron's feature bits (0x80: Keychron RGB, effects 23 per-key and 24 mixed)
//   a8 05, a8 09 S N        Keychron RGB: LED count, per-key colors (read only, for the backup)
//
// Nothing else: never the bootloader, firmware update or reset commands. The effect ids are the
// firmware's (app/src/rgb/rgb_matrix_conf.h), which Keychron's Launcher JSON for this board
// (q1ultra_via_20250915.json) lists the same way: 0 off, 1 solid, 2 breathing, 5 cycle left right,
// 19 reactive multiwide, 21 splash, 22 solid splash, and with Keychron RGB 23 per-key, 24 mixed.
// Noah's own build (~/coding/q1-firmware) adds 25 Lilac Ripple and 26 Lilac Rings ("lilac" in its
// version string), and from "lilac2" on the scene effects 27 Glow, 28 Drift, 29 Candle, 30 Ember,
// 31 Sunrise, 32 Sunset, 33 Rain and 34 Aurora, and from "lilac3" on 35 Lilac Burst.
import Foundation
import IOKit.hid

// Noah's modes, in the order the keyboard's lighting key steps through them: three Lilac Moon modes,
// three classic RGB ones, then off. Hue and saturation are the firmware's 0 to 255. The Lilac Moon
// purple is Noah's own, from the per-key color he set in Keychron's app: hue 183 (the website's
// keyboardBacklight, #5a1fd6), never a pastel. Where q1-light sets the color itself it uses full
// saturation, so the LEDs' green stays off and nothing tints toward white, even at a breath's peak
// or a ring's tail; lighter lavender is only ever a brief accent on a press. Speed is the firmware's
// 0 to 255; brightness is 0 to 255 (132, about half, is what Noah keeps).
struct Preset {
  let name: String
  let about: String
  let effect: UInt8
  /// The effect to use instead on Noah's own firmware build (~/coding/q1-firmware), which reports
  /// "lilac" in its version string.
  var lilacEffect: UInt8? = nil
  /// The effect to use on its scene build ("lilac2" in the version string), before lilacEffect.
  var sceneEffect: UInt8? = nil
  /// The effect to use on its build with Lilac Burst ("lilac3"), before sceneEffect.
  var burstEffect: UInt8? = nil
  let hue: UInt8
  let sat: UInt8
  let speed: UInt8
  let brightness: UInt8
  /// In the lighting key's cycle (Fn+Q, Fn+A); the room's scene modes are set by name only.
  var inKeyCycle = true
}

/// What the keyboard's firmware can show: Keychron's, the Lilac Ripple build, its scene build, or
/// the one with Lilac Burst. The version string says which: "lilac" then the build's number (none is 1).
enum Firmware: Int, Comparable {
  case stock, lilac, scenes, burst
  init(version: String) {
    let v = version.lowercased()
    guard let r = v.range(of: "lilac") else { self = .stock; return }
    let n = Int(v[r.upperBound...].prefix(while: \.isNumber)) ?? 1
    self = n >= 3 ? .burst : n == 2 ? .scenes : .lilac
  }
  static func < (a: Firmware, b: Firmware) -> Bool { a.rawValue < b.rawValue }
}

let purpleHue: UInt8 = 183

let presets: [Preset] = [
  // Lilac Moon.
  // Breathing: the board swells and settles in the purple, one breath about every 6.5 s (the
  // firmware's breath is speed/8 turns of its sine per 256 ms), a little dimmer than "press".
  Preset(name: "chill", about: "Lilac Moon: slow deep purple breathing, dim", effect: 2, hue: purpleHue, sat: 255, speed: 40, brightness: 110),
  // Solid deep purple, full saturation (Noah, 2026-11-30: his per-key colors read paler than chill).
  // Every stock reactive effect is dark between presses, so on stock firmware this mode has no
  // reaction; on the Lilac Ripple build (effect 25, the website's keyboard: this purple steady
  // underneath, a pressed key flashing lavender and rings running out from it) it reacts.
  Preset(name: "press", about: "Lilac Moon: steady deep purple (keys flash and ripple on the Lilac Ripple firmware)", effect: 1, lilacEffect: 25, hue: purpleHue, sat: 255, speed: 128, brightness: 132),
  // On the lilac build, Lilac Rings (effect 26): the website's key flash and rings, lavender to pink
  // to cyan, over a dark board. On stock firmware, Splash, the closest it has: a ring leaves the pressed
  // key at the site's speed (13 keys a second: speed 48) in the purple, its tail shifting toward pink
  // as it fades over about 1.3 s, one ring at a time.
  Preset(name: "ripple", about: "Lilac Moon: a ring of light from each press over a dark board", effect: 21, lilacEffect: 26, hue: purpleHue, sat: 255, speed: 48, brightness: 190),
  // Classic RGB, all slow.
  // Cycle left right: Keychron's spectrum wave (the website's "noah" easter egg), one sweep about
  // every 9 s.
  Preset(name: "rainbow", about: "RGB: slow spectrum wave from left to right", effect: 5, hue: 0, sat: 255, speed: 24, brightness: 132),
  // Cycle out in: rainbow rings round the middle of the board, flowing slowly inward (hue is 1.5 x the
  // distance from the center plus time), a full turn of the colors about every 8 s (time is speed/2
  // per 256 ms).
  Preset(name: "rings", about: "RGB: slow rainbow rings flowing in toward the center", effect: 8, hue: 0, sat: 255, speed: 16, brightness: 132),
  // Cycle pinwheel: the spectrum laid round the board's center, turning once about every 8 s.
  Preset(name: "pinwheel", about: "RGB: the spectrum round the center, turning slowly", effect: 10, hue: 0, sat: 255, speed: 16, brightness: 132),
  Preset(name: "off", about: "all LEDs off", effect: 0, hue: purpleHue, sat: 255, speed: 0, brightness: 0),

  // The room's scene modes (~/me/room/room.yaml sets one per scene), out of the key's cycle. Each
  // names its stock fallback first: the closest a single color can get (solid or a slow breath),
  // with a hue, saturation or speed of its own so `status` can still tell the modes apart. The scene
  // effects ignore hue and saturation (they have their own palettes) except Glow, whose color they set.
  // Hues are the firmware's 0 to 255 (183 is the purple, 150 a cool blue, 20 amber, 130 teal).
  Preset(name: "focus", about: "Focus: a calm cool white, still until you type; keys glow softly as you press them",
         effect: 1, sceneEffect: 27, hue: 150, sat: 40, speed: 128, brightness: 90, inKeyCycle: false),
  Preset(name: "bright", about: "Bright: crisp white, keys glowing as you type",
         effect: 1, sceneEffect: 27, hue: 150, sat: 12, speed: 128, brightness: 170, inKeyCycle: false),
  Preset(name: "dusk", about: "Evening: a warmer, pinker lilac (keys flash and ripple on the Lilac Ripple firmware)",
         effect: 1, lilacEffect: 25, hue: 196, sat: 240, speed: 128, brightness: 120, inKeyCycle: false),
  Preset(name: "call", about: "Call: a quiet soft lilac, keys glowing faintly as you type (no rings on camera)",
         effect: 1, sceneEffect: 27, hue: 190, sat: 200, speed: 128, brightness: 70, inKeyCycle: false),
  Preset(name: "watch", about: "Watch: a faint steady amber under the screen",
         effect: 1, hue: 18, sat: 230, speed: 128, brightness: 18, inKeyCycle: false),
  Preset(name: "drift", about: "Lilac Moon: deep purple and rose flowing slowly across the board",
         effect: 2, sceneEffect: 28, hue: 200, sat: 255, speed: 30, brightness: 120, inKeyCycle: false),
  Preset(name: "candle", about: "Wind down: warm amber candlelight, breathing slowly with a soft flicker",
         effect: 2, sceneEffect: 29, hue: 20, sat: 255, speed: 24, brightness: 110, inKeyCycle: false),
  Preset(name: "ember", about: "Last call: faint coals, each key glowing deep red to orange on its own",
         effect: 2, sceneEffect: 30, hue: 6, sat: 255, speed: 16, brightness: 45, inKeyCycle: false),
  Preset(name: "sunrise", about: "Wake: light rising from the bottom row to the top, red to gold to a pale warm top",
         effect: 1, sceneEffect: 31, hue: 24, sat: 210, speed: 128, brightness: 150, inKeyCycle: false),
  Preset(name: "sunset", about: "Sunset: magenta and pink above, coral and orange below, swaying",
         effect: 1, sceneEffect: 32, hue: 250, sat: 230, speed: 128, brightness: 140, inKeyCycle: false),
  Preset(name: "rain", about: "Rainy day: blue drops falling down a dark navy board",
         effect: 2, sceneEffect: 33, hue: 150, sat: 255, speed: 18, brightness: 150, inKeyCycle: false),
  Preset(name: "aurora", about: "Aurora: green, teal and purple curtains waving slowly",
         effect: 2, sceneEffect: 34, hue: 110, sat: 255, speed: 18, brightness: 150, inKeyCycle: false),
  // Party's burst (the room's party easter egg sets it for about 5 s): fireworks bursting from random
  // keys in saturated rings, white sparks and a full board flash on every beat. On older firmware, the
  // spectrum wave at a fast pace.
  Preset(name: "burst", about: "Party: fireworks bursting across the board, white sparks and a flash on every beat",
         effect: 5, burstEffect: 35, hue: 0, sat: 255, speed: 200, brightness: 200, inKeyCycle: false),
  Preset(name: "gaming", about: "Gaming: teal, a bright flash and rings from every press (a splash on stock firmware)",
         effect: 21, lilacEffect: 25, hue: 130, sat: 255, speed: 128, brightness: 190, inKeyCycle: false),
]

/// The lighting key's modes, in order.
let keyCycle = presets.filter(\.inKeyCycle)

// The lighting keys this tool takes over (layer 1 is the Mac layer's Fn layer, rows and columns
// as in Keychron's JSON): Fn+Q steps the effect forward, Fn+A back. They send F19 and F20, which
// Hammerspoon turns into `q1-light next` and `q1-light prev`.
struct KeyBinding { let name: String; let layer: UInt8; let row: UInt8; let col: UInt8; let stock: UInt16; let ours: UInt16 }
let bindings = [
  KeyBinding(name: "Fn+Q", layer: 1, row: 2, col: 1, stock: 0x7821 /* RGB_MOD */, ours: 0x006E /* F19 */),
  KeyBinding(name: "Fn+A", layer: 1, row: 3, col: 1, stock: 0x7822 /* RGB_RMOD */, ours: 0x006F /* F20 */),
]

let stateDir = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent(".local/state/q1-light")
let originalFile = stateDir.appendingPathComponent("original.json")

struct Failure: Error, CustomStringConvertible { let description: String }

// MARK: The keyboard

final class Keyboard {
  let device: IOHIDDevice
  let product: String
  private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
  private var replies: [[UInt8]] = []

  init() throws {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    // The wired keyboard (0x1210), or Keychron's Ultra-Link 8K receiver (0xd028), which passes the
    // same channel through over 2.4 GHz.
    let match: [[String: Any]] = [0x1210, 0xD028].map {
      [kIOHIDVendorIDKey: 0x3434, kIOHIDProductIDKey: $0,
       kIOHIDPrimaryUsagePageKey: 0xFF60, kIOHIDPrimaryUsageKey: 0x61]
    }
    IOHIDManagerSetDeviceMatchingMultiple(manager, match as CFArray)
    guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !set.isEmpty else {
      throw NotConnected()
    }
    // Wired first.
    let sorted = set.sorted { Self.int($0, kIOHIDProductIDKey) == 0x1210 && Self.int($1, kIOHIDProductIDKey) != 0x1210 }
    device = sorted[0]
    product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Keychron"
    let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
    guard opened == kIOReturnSuccess else {
      throw Failure(description: "Couldn't open the keyboard's HID channel (IOReturn \(opened)).")
    }
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
    let context = Unmanaged.passUnretained(self).toOpaque()
    IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, result, _, _, _, report, length in
      guard result == kIOReturnSuccess, let context else { return }
      let me = Unmanaged<Keyboard>.fromOpaque(context).takeUnretainedValue()
      me.replies.append(Array(UnsafeBufferPointer(start: report, count: length)))
    }, context)
  }

  static func int(_ device: IOHIDDevice, _ key: String) -> Int {
    (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? 0
  }

  /// Sends one report and returns the keyboard's answer: the first report that starts with the same
  /// `match` bytes (other apps, such as Keychron's, may be talking to it at the same time).
  func send(_ bytes: [UInt8], match: Int? = nil) throws -> [UInt8] {
    var report = [UInt8](repeating: 0, count: 32)
    report.replaceSubrange(0..<bytes.count, with: bytes)
    replies.removeAll()
    let sent = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, report, report.count)
    guard sent == kIOReturnSuccess else { throw Failure(description: "Couldn't write to the keyboard (IOReturn \(sent)).") }
    let header = Array(bytes.prefix(match ?? bytes.count))
    let deadline = Date().addingTimeInterval(1.5)
    while Date() < deadline {
      CFRunLoopRunInMode(.defaultMode, 0.02, true)
      if let reply = replies.first(where: { Array($0.prefix(header.count)) == header }) { return reply }
      if let reply = replies.first(where: { $0.first == 0xFF }) {
        throw Failure(description: "The keyboard doesn't know command \(hex(bytes)) (answered \(hex(Array(reply.prefix(4))))).")
      }
    }
    throw Failure(description: "The keyboard didn't answer \(hex(bytes)).")
  }

  func protocolVersion() throws -> Int {
    let r = try send([0x01])
    return Int(r[1]) << 8 | Int(r[2])
  }

  func firmware() throws -> String {
    let r = try send([0xA1])
    let text = r.dropFirst().prefix { $0 != 0 }
    return String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespaces)
  }

  func layerCount() throws -> Int { Int(try send([0x11])[1]) }

  /// Keychron's per-key RGB colors (command a8: 05 is the LED count, 09 reads up to 9 LEDs from a
  /// start; byte 2 of the answer is 0 on success), or nil on firmware without Keychron RGB (a2's bit 7).
  func perKeyColors() throws -> [String]? {
    guard try send([0xA2])[1] & 0x80 != 0 else { return nil }
    let count = Int(try send([0xA8, 0x05], match: 2)[3])
    var colors: [String] = []
    var start = 0
    while start < count {
      let n = min(9, count - start)
      let r = try send([0xA8, 0x09, UInt8(start), UInt8(n)], match: 2)
      guard r[2] == 0 else { throw Failure(description: "The keyboard refused to read per-key colors at LED \(start).") }
      for i in 0..<n { colors.append("\(r[3 + i * 3]) \(r[4 + i * 3]) \(r[5 + i * 3])") }
      start += n
    }
    return colors
  }

  func keycode(layer: UInt8, row: UInt8, col: UInt8) throws -> UInt16 {
    let r = try send([0x04, layer, row, col])
    return UInt16(r[4]) << 8 | UInt16(r[5])
  }

  func setKeycode(layer: UInt8, row: UInt8, col: UInt8, _ code: UInt16) throws {
    _ = try send([0x05, layer, row, col, UInt8(code >> 8), UInt8(code & 0xFF)])
  }

  struct Lighting: Codable, Equatable {
    var effect: UInt8, hue: UInt8, sat: UInt8, speed: UInt8, brightness: UInt8
  }

  func lighting() throws -> Lighting {
    let brightness = try send([0x08, 0x03, 0x01])[3]
    let effect = try send([0x08, 0x03, 0x02])[3]
    let speed = try send([0x08, 0x03, 0x03])[3]
    let color = try send([0x08, 0x03, 0x04])
    return Lighting(effect: effect, hue: color[3], sat: color[4], speed: speed, brightness: brightness)
  }

  /// Sets every value, saves it to flash, and reads it back to be sure.
  func apply(_ l: Lighting) throws {
    // Effect first: it turns the matrix on (0 turns it off), and the rest apply to it.
    _ = try send([0x07, 0x03, 0x02, l.effect], match: 3)
    if l.effect != 0 {
      _ = try send([0x07, 0x03, 0x04, l.hue, l.sat], match: 3)
      _ = try send([0x07, 0x03, 0x03, l.speed], match: 3)
      _ = try send([0x07, 0x03, 0x01, wire(l.brightness)], match: 3)
    }
    _ = try send([0x09, 0x03], match: 2)
    let now = try lighting()
    let applied = l.effect == 0 ? now.effect == 0
      : now.effect == l.effect && now.hue == l.hue && now.sat == l.sat && now.speed == l.speed
        && now.brightness == stored(l.brightness)
    guard applied else { throw Failure(description: "The keyboard reads back \(describe(now)), not \(describe(l)).") }
  }
}

extension Keyboard {
  /// Sets the brightness alone, keeping the effect, and saves it.
  func setBrightness(_ b: UInt8) throws {
    _ = try send([0x07, 0x03, 0x01, wire(b)], match: 3)
    _ = try send([0x09, 0x03], match: 2)
    let now = try send([0x08, 0x03, 0x01])[3]
    guard now == stored(b) else { throw Failure(description: "The keyboard reads back brightness \(now), not \(b).") }
  }
}

/// What to send for brightness `b`: the firmware stores (sent * 255) >> 8 and reads that back as is.
func wire(_ b: UInt8) -> UInt8 {
  UInt8((0...255).first { ($0 * 255) >> 8 >= Int(b) } ?? 255)
}

/// What the firmware keeps for brightness `b`: `b` itself, except 255, which it can't store and keeps as 254.
func stored(_ b: UInt8) -> UInt8 { UInt8((Int(wire(b)) * 255) >> 8) }

func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }

func describe(_ l: Keyboard.Lighting) -> String {
  "effect \(l.effect), hue \(l.hue), sat \(l.sat), speed \(l.speed), brightness \(l.brightness)"
}

func effect(_ p: Preset, on fw: Firmware) -> UInt8 {
  (fw >= .burst ? p.burstEffect : nil) ?? (fw >= .scenes ? p.sceneEffect : nil) ?? (fw >= .lilac ? p.lilacEffect : nil) ?? p.effect
}

func lighting(_ p: Preset, on fw: Firmware) -> Keyboard.Lighting {
  .init(effect: effect(p, on: fw), hue: p.hue, sat: p.sat, speed: p.speed, brightness: p.brightness)
}

/// Which preset the keyboard is showing, whatever the knob has since done to its brightness: the
/// one with its effect, hue, saturation and speed, or else the key cycle's mode with its effect
/// (each has its own, so a color changed in Keychron's app still reads as that mode).
func current(_ l: Keyboard.Lighting, on fw: Firmware) -> Preset? {
  presets.first { effect($0, on: fw) == l.effect && $0.hue == l.hue && $0.sat == l.sat && $0.speed == l.speed }
    ?? keyCycle.first { effect($0, on: fw) == l.effect }
}

/// Two modes that look the same to `current` on some firmware: a mistake in the table above.
func ambiguousModes() -> [String] {
  var seen: [String: String] = [:], clashes: [String] = []
  for fw in [Firmware.stock, .lilac, .scenes, .burst] {
    for p in presets where p.effect != 0 {
      let key = "\(fw) \(effect(p, on: fw)) \(p.hue) \(p.sat) \(p.speed)"
      if let other = seen[key] { clashes.append("\(other) and \(p.name) on \(fw) firmware") } else { seen[key] = p.name }
    }
  }
  return clashes
}

// MARK: The original settings, to go back to

struct Original: Codable {
  var saved: String
  var firmware: String
  var lighting: Keyboard.Lighting
  var keys: [String: UInt16] // "layer,row,col": keycode
  // Effect 23's colors (Keychron's per-key RGB), one "hue sat val" per LED, for the record: q1-light
  // never changes them, so restore doesn't need them, but a firmware update or reset would lose them.
  var perKey: [String]?
}

func key(_ b: KeyBinding) -> String { "\(b.layer),\(b.row),\(b.col)" }

/// Before the first change, what the keyboard had: kept for good, so `restore` can always go back.
func saveOriginal(_ kb: Keyboard) throws {
  if FileManager.default.fileExists(atPath: originalFile.path) { return }
  var keys: [String: UInt16] = [:]
  for b in bindings { keys[key(b)] = try kb.keycode(layer: b.layer, row: b.row, col: b.col) }
  let original = Original(saved: ISO8601DateFormatter().string(from: Date()), firmware: try kb.firmware(),
                          lighting: try kb.lighting(), keys: keys, perKey: try kb.perKeyColors())
  try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  try encoder.encode(original).write(to: originalFile, options: .atomic)
}

func loadOriginal() throws -> Original {
  guard let data = try? Data(contentsOf: originalFile) else {
    throw Failure(description: "Nothing to restore: \(originalFile.path) doesn't exist (no change was ever made).")
  }
  return try JSONDecoder().decode(Original.self, from: data)
}

// MARK: Commands
//
// A stable interface for other programs (noah-os's room lighting drives it): the subcommands and
// the JSON fields below only ever gain things. Exit codes: 0 done, 1 failed, 2 usage, 3 the keyboard
// isn't connected.

let usage = """
usage: q1-light set <mode> | <mode> | next | prev | brightness <0-100> | status [--json]
                | modes [--json] | bind | unbind | restore

modes, in the lighting key's order:
\(keyCycle.map { "  \($0.name.padding(toLength: 9, withPad: " ", startingAt: 0))\($0.about)" }.joined(separator: "\n"))

the room's scene modes (by name only; on Keychron's firmware each falls back to a still or
breathing color, on the Lilac scene firmware it has its own effect):
\(presets.filter { !$0.inKeyCycle }.map { "  \($0.name.padding(toLength: 9, withPad: " ", startingAt: 0))\($0.about)" }.joined(separator: "\n"))

  set <mode>          that mode (`q1-light <mode>` is the same)
  next, prev          the key cycle's mode after (before) the one showing; anything else goes to \(keyCycle[0].name)
  brightness <0-100>  the brightness in percent, keeping the mode (the next mode change sets its own)
  status [--json]     firmware, lighting, which mode it is, and what Fn+Q and Fn+A do
  modes [--json]      the modes, the key cycle's first
  bind                Fn+Q and Fn+A send F19 and F20 (Hammerspoon: next and prev)
  unbind              back to the keyboard's own effect keys (RGB_MOD, RGB_RMOD)
  restore             the lighting and keys the keyboard had before q1-light first changed them
                      (\(originalFile.path))
Every change is saved on the keyboard, so it stays after unplugging. Exit codes: 0 done,
1 failed, 2 usage, 3 the keyboard isn't connected.
"""

struct NotConnected: Error, CustomStringConvertible {
  let description = "The Q1 Ultra isn't connected (plug it in by USB, or its 2.4 GHz receiver)."
}

func printJSON(_ value: Any) {
  let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
  print(String(decoding: data, as: UTF8.self))
}

func usageError() -> Never {
  FileHandle.standardError.write((usage + "\n").data(using: .utf8)!)
  exit(2)
}

func run(_ args: [String]) throws {
  let clashes = ambiguousModes()
  guard clashes.isEmpty else { throw Failure(description: "modes that read back the same: \(clashes.joined(separator: ", "))") }
  guard let command = args.first else { print(usage); return }
  let json = args.dropFirst().contains("--json")
  if ["-h", "--help", "help"].contains(command) { print(usage); return }
  if command == "modes" {
    guard args.count == 1 || (args.count == 2 && json) else { usageError() }
    if json {
      printJSON(presets.map { ["name": $0.name, "about": $0.about, "inKeyCycle": $0.inKeyCycle] as [String: Any] })
    } else {
      presets.forEach { print($0.name) }
    }
    return
  }

  // Which mode to set, checked before touching the keyboard.
  var preset: Preset?
  var percent: Int?
  switch command {
  case "set":
    guard args.count == 2, let p = presets.first(where: { $0.name == args[1] }) else { usageError() }
    preset = p
  case "brightness":
    guard args.count == 2, let p = Int(args[1]), (0...100).contains(p) else { usageError() }
    percent = p
  case "status":
    guard args.count == 1 || (args.count == 2 && json) else { usageError() }
  case "next", "prev", "bind", "unbind", "restore":
    guard args.count == 1 else { usageError() }
  default:
    guard args.count == 1, let p = presets.first(where: { $0.name == command }) else { usageError() }
    preset = p
  }

  let kb: Keyboard
  do { kb = try Keyboard() } catch let error as NotConnected {
    if json { printJSON(["connected": false]) }
    throw error
  }
  let version = try kb.protocolVersion()
  guard version == 0x000C else {
    throw Failure(description: "Unexpected protocol version \(String(format: "0x%04x", version)) (expected 0x000c, Keychron's ZMK launcher). Not touching it.")
  }
  let firmware = try kb.firmware()
  let fw = Firmware(version: firmware)

  func show(_ l: Keyboard.Lighting) {
    if let p = current(l, on: fw) {
      print("\(p.name): \(describe(l))")
    } else {
      print("not one of q1-light's modes: \(describe(l))")
    }
  }

  switch command {
  case "status":
    let l = try kb.lighting()
    var keys: [String: String] = [:]
    for b in bindings {
      let code = try kb.keycode(layer: b.layer, row: b.row, col: b.col)
      keys[b.name] = code == b.ours ? "q1-light" : code == b.stock ? "stock" : String(format: "0x%04x", code)
    }
    if json {
      let mode = current(l, on: fw)?.name
      printJSON([
        "connected": true, "product": kb.product, "firmware": firmware, "lilacFirmware": fw >= .lilac,
        "sceneFirmware": fw >= .scenes,
        "mode": mode as Any? ?? NSNull(), "on": l.effect != 0,
        "effect": l.effect, "hue": l.hue, "sat": l.sat, "speed": l.speed, "brightness": l.brightness,
        "brightnessPercent": Int((Double(l.brightness) * 100 / 255).rounded()),
        "modes": presets.map(\.name), "keys": keys,
      ])
    } else {
      print("\(kb.product), firmware \(firmware), \(try kb.layerCount()) layers")
      show(l)
      for b in bindings {
        let what = ["q1-light": "q1-light (F\(b.ours - 0x6E + 19))", "stock": "the keyboard's own effect step"][keys[b.name]!] ?? "keycode \(keys[b.name]!)"
        print("\(b.name): \(what)")
      }
    }
  case "next", "prev":
    let now = try kb.lighting()
    let step = command == "next" ? 1 : keyCycle.count - 1
    let showing = current(now, on: fw)
    let i = keyCycle.firstIndex { $0.name == showing?.name }.map { ($0 + step) % keyCycle.count } ?? 0
    try saveOriginal(kb)
    try kb.apply(lighting(keyCycle[i], on: fw))
    show(try kb.lighting())
  case "brightness":
    try saveOriginal(kb)
    try kb.setBrightness(UInt8((Double(percent!) * 255 / 100).rounded()))
    show(try kb.lighting())
  case "bind", "unbind":
    try saveOriginal(kb)
    for b in bindings {
      let code = command == "bind" ? b.ours : b.stock
      try kb.setKeycode(layer: b.layer, row: b.row, col: b.col, code)
      let back = try kb.keycode(layer: b.layer, row: b.row, col: b.col)
      guard back == code else { throw Failure(description: String(format: "%@ reads back 0x%04x, not 0x%04x.", b.name, back, code)) }
      print(String(format: "%@: 0x%04x", b.name, code))
    }
  case "restore":
    let original = try loadOriginal()
    try kb.apply(original.lighting)
    for b in bindings {
      guard let code = original.keys[key(b)] else { continue }
      try kb.setKeycode(layer: b.layer, row: b.row, col: b.col, code)
    }
    print("Restored what the keyboard had on \(original.saved).")
    show(try kb.lighting())
  default:
    try saveOriginal(kb)
    try kb.apply(lighting(preset!, on: fw))
    show(try kb.lighting())
  }
}

do {
  try run(Array(CommandLine.arguments.dropFirst()))
} catch {
  FileHandle.standardError.write("q1-light: \(error)\n".data(using: .utf8)!)
  exit(error is NotConnected ? 3 : 1)
}
