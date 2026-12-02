// Edge Guard: macOS's menu bar never slides down, because the pointer never reaches a screen's
// top edge. It clamps mouse movement where events enter the window server (a HID event tap), so
// even a fast flick stops one point short: a tap later on, as Hammerspoon's are, sees the move
// only after the cursor has touched the edge and the menu bar has started to show.
//
// Only edges with no display above them are held, so the pointer still crosses to a display
// stacked on top. It needs Accessibility (System Settings, Privacy and Security); without it, it
// asks once and waits. The Lilac Moon bar (home/.config/sketchybar) takes the menu bar's place.
import AppKit
import CoreGraphics

/// The top edge of each display that has nothing above it, in global display coordinates
/// (origin at the main display's top left, y growing downward).
var edges: [CGRect] = []

func measureEdges() {
  var count: UInt32 = 0
  CGGetActiveDisplayList(0, nil, &count)
  var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
  CGGetActiveDisplayList(count, &ids, &count)
  let frames = ids.map { CGDisplayBounds($0) }
  edges = frames.filter { f in
    !frames.contains { g in
      g != f && abs(g.maxY - f.minY) <= 1 && g.minX < f.maxX && g.maxX > f.minX
    }
  }
}

var tap: CFMachPort?

let callback: CGEventTapCallBack = { _, type, event, _ in
  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    return Unmanaged.passUnretained(event)
  }
  let p = event.location
  for e in edges where p.x >= e.minX && p.x < e.maxX && p.y < e.minY + 1 {
    event.location = CGPoint(x: p.x, y: e.minY + 1)
    if event.getDoubleValueField(.mouseEventDeltaY) < 0 {
      event.setDoubleValueField(.mouseEventDeltaY, value: 0)
    }
    break
  }
  return Unmanaged.passUnretained(event)
}

func start() -> Bool {
  let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
  let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
  guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                     eventsOfInterest: mask, callback: callback, userInfo: nil) else { return false }
  tap = port
  let source = CFMachPortCreateRunLoopSource(nil, port, 0)
  CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
  CGEvent.tapEnable(tap: port, enable: true)
  return true
}

measureEdges()
CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
  if !flags.contains(.beginConfigurationFlag) { measureEdges() }
}, nil)

let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
if !AXIsProcessTrustedWithOptions(prompt) {
  FileHandle.standardError.write(Data("edge-guard: waiting for Accessibility\n".utf8))
}
// Until Accessibility is granted the tap can't be made: try again every few seconds.
Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { timer in
  if tap == nil, AXIsProcessTrusted(), start() {
    FileHandle.standardError.write(Data("edge-guard: holding \(edges.count) top edge(s)\n".utf8))
    timer.invalidate()
  }
}.fire()

NSApplication.shared.setActivationPolicy(.prohibited)
NSApplication.shared.run()
