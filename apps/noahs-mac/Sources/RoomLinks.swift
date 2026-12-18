// Every room action as a noahsmac:// link, so the Lilac Moon bar can draw the menu and run its
// actions through this app (MenuExport.swift writes the links; App.swift opens them).
import Foundation

extension RoomAction {
  /// The link for this action: noahsmac://room?do=<value>.
  var link: String {
    var c = URLComponents()
    c.scheme = "noahsmac"
    c.host = "room"
    c.queryItems = [URLQueryItem(name: "do", value: value)]
    return c.string ?? "noahsmac://room"
  }

  var value: String {
    switch self {
    case .scene(let key): "scene:\(key)"
    case .roomOff: "off"
    case .leaving: "leaving"
    case .bed: "bed"
    case .pause: "pause"
    case .resume: "resume"
    case .wakeLights(let on): "wake-lights:\(on ? "on" : "off")"
    case .wakeTime(let at?, let tomorrow): "wake-time:\(at)\(tomorrow ? ":tomorrow" : "")"
    case .wakeTime(nil, _): "wake-time:auto"
    case .keyboardMode(let mode): "keyboard:\(mode)"
    case .keyboardBrightness(let percent): "keyboard-brightness:\(percent)"
    case .pickWakeTime(let tomorrow): "wake-time-pick:\(tomorrow ? "tomorrow" : "every")"
    case .openPage: "open-page"
    }
  }

  init?(value: String) {
    let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
    let head = parts.first ?? "", rest = parts.count > 1 ? parts[1] : ""
    switch head {
    case "scene" where !rest.isEmpty: self = .scene(rest)
    case "off": self = .roomOff
    case "leaving": self = .leaving
    case "bed": self = .bed
    case "pause": self = .pause
    case "resume": self = .resume
    case "wake-lights": self = .wakeLights(rest == "on")
    case "wake-time" where rest == "auto": self = .wakeTime(nil, tomorrow: false)
    case "wake-time" where !rest.isEmpty:
      let tomorrow = rest.hasSuffix(":tomorrow")
      self = .wakeTime(tomorrow ? String(rest.dropLast(":tomorrow".count)) : rest, tomorrow: tomorrow)
    case "keyboard" where !rest.isEmpty: self = .keyboardMode(rest)
    case "keyboard-brightness": if let n = Int(rest) { self = .keyboardBrightness(n) } else { return nil }
    case "wake-time-pick" where rest == "tomorrow" || rest == "every": self = .pickWakeTime(tomorrow: rest == "tomorrow")
    case "open-page": self = .openPage
    default: return nil
    }
  }
}
