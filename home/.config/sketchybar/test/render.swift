// Draws the bar offscreen from what test/bar.sh dumped (SketchyBar's --query of the bar and every
// item), at 2x, as a PNG, and prints the WCAG contrast of every text on the bar. No window and no
// Screen Recording permission: CoreGraphics and CoreText, with the fonts installed on this Mac.
//
//   swift test/render.swift <bar.sh out folder> <out.png> [<item>]
//
// It draws what SketchyBar lays out: each item's rect from its bounding_rects, brackets behind
// their members, backgrounds, icons, labels and graphs. Given an item, it draws that item's
// popup instead (bar.sh --popup=<item> opens it before the dump), its rows on the popup's
// background. Not drawn: sliders, shadows, and the blur (the wallpaper is an invented Lilac Moon
// night, smooth enough that blur would barely change it), so a last look at the real bar after a
// rebuild is still worth it.
import AppKit
import CoreText

let args = CommandLine.arguments
guard args.count == 3 || args.count == 4 else {
  FileHandle.standardError.write("usage: swift render.swift <bar.sh out folder> <out.png> [<item>]\n".data(using: .utf8)!)
  exit(2)
}
let folder = URL(fileURLWithPath: args[1])
let scale: CGFloat = 2

func json(_ name: String) -> Any {
  let data = try! Data(contentsOf: folder.appendingPathComponent(name))
  return try! JSONSerialization.jsonObject(with: data)
}
let bar = json("bar.json") as! [String: Any]
let items = json("items.json") as! [[String: Any]]

// MARK: values as SketchyBar prints them

struct RGBA {
  var r, g, b, a: CGFloat
  init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
  init(_ hex: Any?) { // "0xAARRGGBB"
    let v = UInt32((hex as? String ?? "0x0").dropFirst(2), radix: 16) ?? 0
    self.init(r: CGFloat((v >> 16) & 0xff) / 255, g: CGFloat((v >> 8) & 0xff) / 255,
              b: CGFloat(v & 0xff) / 255, a: CGFloat(v >> 24) / 255)
  }
  var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
  var hex: String { String(format: "#%02x%02x%02x", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5)) }
  // This color laid over an opaque one.
  func over(_ under: RGBA) -> RGBA {
    RGBA(r: r * a + under.r * (1 - a), g: g * a + under.g * (1 - a), b: b * a + under.b * (1 - a), a: 1)
  }
  var luminance: CGFloat {
    func lin(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
  }
}

func contrast(_ a: RGBA, _ b: RGBA) -> CGFloat {
  let (l1, l2) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
  return (l1 + 0.05) / (l2 + 0.05)
}

func num(_ v: Any?) -> CGFloat {
  if let n = v as? NSNumber { return CGFloat(truncating: n) }
  if let s = v as? String, let d = Double(s) { return CGFloat(d) }
  return 0
}
func on(_ v: Any?) -> Bool { (v as? String) == "on" }
func dict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }

// "Maple Mono NF:Medium:13.00"
func font(_ spec: Any?) -> CTFont {
  let parts = (spec as? String ?? "").split(separator: ":").map(String.init)
  let size = parts.count > 2 ? CGFloat(Double(parts[2]) ?? 13) : 13
  let attrs: [CFString: Any] = [kCTFontFamilyNameAttribute: parts.first ?? "", kCTFontStyleNameAttribute: parts.count > 1 ? parts[1] : "Regular"]
  return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attrs as CFDictionary), size, nil)
}

func line(_ text: String, _ spec: Any?, _ color: RGBA) -> (CTLine, CTFont) {
  let f = font(spec)
  let s = NSAttributedString(string: text, attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): f,
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cg,
  ])
  return (CTLineCreateWithAttributedString(s), f)
}

// MARK: the canvas: the band with the bar's own color, or a popup, over an invented wallpaper

let rects = items.compactMap { item -> (String, CGRect)? in
  guard let name = item["name"] as? String, let r = dict(item["bounding_rects"]).values.first as? [String: Any],
        let o = r["origin"] as? [Any], let s = r["size"] as? [Any] else { return nil }
  return (name, CGRect(x: num(o[0]), y: num(o[1]), width: num(s[0]), height: num(s[1])))
}
let rect = Dictionary(rects, uniquingKeysWith: { a, _ in a })

// A popup's rows, only those SketchyBar placed (a hidden one sits at -9999).
let popupOwner = args.count == 4 ? items.first { ($0["name"] as? String) == args[3] } : nil
let popup = dict(popupOwner?["popup"])
let popupRows = Set((popup["items"] as? [String] ?? []).filter { (rect[$0]?.minX ?? -9999) > -9000 })
let frame: CGRect, panel: CGRect?
if popupOwner != nil {
  guard let first = popupRows.first.flatMap({ rect[$0] }) else { fatalError("\(args[3])'s popup isn't open in items.json") }
  let rows = popupRows.reduce(first) { $0.union(rect[$1]!) }
  let border = num(dict(popup["background"])["border_width"])
  panel = rows.insetBy(dx: -border, dy: -border)
  frame = panel!.insetBy(dx: -12, dy: -12)
} else {
  guard let band = rect["edge.band"] else { fatalError("no edge.band in items.json: did the config finish?") }
  (frame, panel) = (band, nil)
}

let width = Int(frame.width * scale), height = Int(frame.height * scale)
let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: scale, y: scale)
ctx.setShouldSmoothFonts(on(bar["font_smoothing"]))

// SketchyBar's rects count y down from the screen's top; this canvas counts up from its bottom.
func local(_ r: CGRect) -> CGRect {
  CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
}

let wallTop = RGBA(r: 0x39 / 255.0, g: 0x35 / 255.0, b: 0x52 / 255.0, a: 1) // overlay
let wallBottom = RGBA(r: 0x4a / 255.0, g: 0x3f / 255.0, b: 0x66 / 255.0, a: 1) // selection: the lilac glow
let wall = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [wallTop.cg, wallBottom.cg] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(wall, start: CGPoint(x: 0, y: frame.height), end: CGPoint(x: frame.width, y: 0), options: [])
// What text with no background of its own sits on: the bar's color, or the popup's, over the
// wallpaper's middle.
let wallMiddle = RGBA(r: (wallTop.r + wallBottom.r) / 2, g: (wallTop.g + wallBottom.g) / 2,
                      b: (wallTop.b + wallBottom.b) / 2, a: 1)
let ground: RGBA
if let panel {
  let bg = dict(popup["background"])
  ground = RGBA(bg["color"]).over(wallMiddle)
  drawBackground(bg, in: local(panel))
} else {
  let barColor = RGBA(bar["color"])
  ctx.setFillColor(barColor.cg)
  ctx.fill(CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
  ground = barColor.over(wallMiddle)
}

// MARK: drawing

func drawBackground(_ bg: [String: Any], in r: CGRect) {
  guard on(bg["drawing"]) else { return }
  let h = num(bg["height"]) > 0 ? num(bg["height"]) : r.height
  let box = CGRect(x: r.minX + num(bg["x_offset"]), y: r.midY - h / 2 + num(bg["y_offset"]), width: r.width, height: h)
  let radius = min(num(bg["corner_radius"]), h / 2, box.width / 2)
  let border = num(bg["border_width"])
  ctx.setFillColor(RGBA(bg["color"]).cg)
  ctx.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
  ctx.fillPath()
  if border > 0 {
    let inset = box.insetBy(dx: border / 2, dy: border / 2)
    ctx.setStrokeColor(RGBA(bg["border_color"]).cg)
    ctx.setLineWidth(border)
    ctx.addPath(CGPath(roundedRect: inset, cornerWidth: max(0, radius - border / 2), cornerHeight: max(0, radius - border / 2), transform: nil))
    ctx.strokePath()
  }
}

// The color right under an item's text: its own background, else its bracket's, else the ground.
func under(_ item: [String: Any], brackets: [[String: Any]]) -> RGBA {
  var c = ground
  let name = item["name"] as? String ?? ""
  for b in brackets where (b["bracket"] as? [String] ?? []).contains(name) {
    let bg = dict(dict(b["geometry"])["background"])
    if on(bg["drawing"]) { c = RGBA(bg["color"]).over(c) }
  }
  let bg = dict(dict(item["geometry"])["background"])
  if on(bg["drawing"]) { c = RGBA(bg["color"]).over(c) }
  return c
}

var report: [(item: String, part: String, text: String, color: RGBA, bg: RGBA)] = []

// Draws an icon or label starting at x; returns how wide it is. SketchyBar measures text by its
// ink (the glyphs' path bounds, rounded), not its advance, and draws it so the ink starts right
// after the padding: a Nerd Font icon's ink is wider than its cell, so this matters.
func drawText(_ t: [String: Any], at x: CGFloat, in r: CGRect, name: String, part: String, bg: RGBA) -> CGFloat {
  guard on(t["drawing"]) else { return 0 }
  let text = t["value"] as? String ?? ""
  let color = RGBA(t["color"])
  let (l, f) = line(text, t["font"], color)
  let ink = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
  let textWidth = text.isEmpty ? 0 : CGFloat(Int(ink.width + 1.5))
  let (padL, padR, fixed) = (num(t["padding_left"]), num(t["padding_right"]), num(t["width"]))
  var tx = x + padL
  if fixed > 0 && (t["align"] as? String) == "center" { tx = x + (fixed - textWidth) / 2 }
  if fixed > 0 && (t["align"] as? String) == "right" { tx = x + fixed - textWidth - padR }
  if !text.isEmpty {
    let baseline = r.midY - (CTFontGetAscent(f) - CTFontGetDescent(f)) / 2 + num(t["y_offset"])
    ctx.textPosition = CGPoint(x: tx - CGFloat(Int(ink.minX + 0.5)), y: baseline)
    CTLineDraw(l, ctx)
    report.append((name, part, text, color, bg))
  }
  return fixed > 0 ? fixed : max(0, padL + textWidth + padR)
}

func drawGraph(_ item: [String: Any], at x: CGFloat, in r: CGRect) -> CGFloat {
  let g = dict(item["graph"])
  let data = (g["data"] as? [Any] ?? []).map(num)
  guard data.count > 1 else { return 0 }
  // A ring: the newest value sits just before the first zero after the pushed ones.
  let cursor = (data.lastIndex(where: { $0 > 0 }).map { $0 + 1 } ?? 0) % data.count
  let values = Array(data[cursor...] + data[..<cursor])
  let bgH = num(dict(dict(item["geometry"])["background"])["height"])
  let h = bgH > 0 ? bgH : r.height
  let box = CGRect(x: x, y: r.midY - h / 2, width: CGFloat(data.count), height: h)
  let step = box.width / CGFloat(values.count - 1)
  let path = CGMutablePath()
  for (i, v) in values.enumerated() {
    let p = CGPoint(x: box.minX + CGFloat(i) * step, y: box.minY + min(1, v) * box.height)
    i == 0 ? path.move(to: p) : path.addLine(to: p)
  }
  let fill = path.mutableCopy()!
  fill.addLine(to: CGPoint(x: box.maxX, y: box.minY))
  fill.addLine(to: CGPoint(x: box.minX, y: box.minY))
  fill.closeSubpath()
  ctx.setFillColor(RGBA(g["fill_color"]).cg)
  ctx.addPath(fill)
  ctx.fillPath()
  ctx.setStrokeColor(RGBA(g["color"]).cg)
  ctx.setLineWidth(num(g["line_width"]))
  ctx.addPath(path)
  ctx.strokePath()
  return box.width
}

// Where an item draws on this canvas: the popup's rows, else what is on the bar.
func shown(_ item: [String: Any]) -> CGRect? {
  let geometry = dict(item["geometry"])
  guard on(geometry["drawing"]), let name = item["name"] as? String, name != "edge.band",
        panel == nil ? (geometry["position"] as? String) != "popup" : popupRows.contains(name),
        let r = rect[name], r.minX > -9000 else { return nil }
  return local(r)
}

let brackets = items.filter { ($0["type"] as? String) == "bracket" }
for b in brackets {
  if let r = shown(b) { drawBackground(dict(dict(b["geometry"])["background"]), in: r) }
}
for item in items where (item["type"] as? String) != "bracket" {
  guard let r = shown(item), let name = item["name"] as? String else { continue }
  let geometry = dict(item["geometry"])
  drawBackground(dict(geometry["background"]), in: r)
  let bg = under(item, brackets: brackets)
  var x = r.minX
  x += drawText(dict(item["icon"]), at: x, in: r, name: name, part: "icon", bg: bg)
  if (item["type"] as? String) == "graph" { x += drawGraph(item, at: x, in: r) }
  _ = drawText(dict(item["label"]), at: x, in: r, name: name, part: "label", bg: bg)
}

// MARK: out

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: frame.width, height: frame.height)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))

// An icon (a Nerd Font glyph, or an app font name like ":finder:") is a graphic: WCAG asks 3:1.
// Text asks 4.5:1; between 3 and 4.5 it may only qualify other text (a date, how soon).
func isIcon(_ s: String) -> Bool {
  (s.count > 2 && s.hasPrefix(":") && s.hasSuffix(":"))
    || s.unicodeScalars.allSatisfy { (0xE000...0xF8FF).contains($0.value) || $0.value >= 0xF0000 }
}

print("WCAG contrast of each text and icon over what is under it")
print(" ratio  needs  color on ground     item: what")
for r in report {
  let ratio = contrast(r.color.over(r.bg), r.bg)
  let icon = isIcon(r.text)
  let verdict = icon ? (ratio < 3 ? "  FAILS" : "")
    : ratio < 3 ? "  FAILS" : ratio < 4.5 ? "  secondary text only" : ""
  print(String(format: "%6.2f  %@  %@ on %@  %@: %@ %@%@", ratio, icon ? "3.0" : "4.5", r.color.hex, r.bg.hex, r.item,
               r.part, icon ? "(icon)" : "\"" + String(r.text.prefix(24)) + "\"", verdict))
}
print("wrote \(args[2]) (\(width) x \(height) px)")
