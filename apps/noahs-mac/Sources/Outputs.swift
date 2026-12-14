// The sound outputs for the bar's Controls (items/controls.lua): the wired ones CoreAudio lists,
// and the AirPlay receivers, which CoreAudio doesn't. macOS keeps AirPlay out of CoreAudio's list
// until one is playing, and then shows it only as one device named "AirPlay", with no data sources
// to pick a receiver by. So the receivers come from where AirPlay itself announces them: Bonjour's
// _airplay._tcp, browsed over the network (and peer to peer while AirDrop is on), with the names
// seen before (airplay.json) and the ones in my settings (`airPlayReceivers`), since a receiver
// reached only over a direct link isn't always announced while the Mac's AirDrop link is down.
// AVRouteDetector says whether any route is nearby at all.
//
// Picking: a wired output, or AirPlay while CoreAudio's AirPlay device is there and plays to that
// receiver, becomes the default output through CoreAudio. Anything else (a receiver not playing
// yet) opens the Sound settings' output list, where macOS's own picker connects it: no public
// interface lets an app send the whole Mac's sound to an AirPlay receiver.
//
// The rows go to outputs.json, in the moon's menu format (MenuExport.swift), and the bar gets
// `noah_outputs` each time it asks (noahsmac://outputs, when Controls opens).
import AVFoundation
import AppKit
import CoreAudio
import Network

struct AudioDevice: Equatable, Sendable {
  var id: AudioObjectID
  var uid: String
  var name: String
  var airPlay = false
}

/// An AirPlay receiver as Bonjour announces it: its name and the ids in its TXT record (deviceid,
/// pi, psi, gid), lowercased, which CoreAudio's AirPlay device carries in its UID while it plays.
struct Receiver: Equatable, Sendable {
  var name: String
  var ids: [String] = []
}

enum Outputs {
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/outputs.json")
  static let remembered = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/airplay.json")
  static let soundSettings = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!

  /// Everything the list is made from.
  struct Seen: Equatable, Sendable {
    var devices: [AudioDevice] = []
    /// The default output's UID.
    var current: String?
    /// Receivers announced now.
    var receivers: [Receiver] = []
    /// Receiver names from before and from my settings.
    var known: [String] = []
    /// Whether AVRouteDetector finds any route nearby.
    var routes = false
  }

  enum Choice: Equatable { case device(AudioObjectID), picker }

  /// Every receiver's name, the announced ones first, each once.
  static func names(_ s: Seen) -> [String] {
    var seen = Set<String>()
    return (s.receivers.map(\.name) + s.known).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
  }

  /// The receiver CoreAudio's AirPlay device plays to: the announced one whose id is in the device's
  /// UID, else the only receiver there is to play to.
  static func playing(_ s: Seen) -> String? {
    guard let device = s.devices.first(where: \.airPlay) else { return nil }
    let uid = device.uid.lowercased()
    if let match = s.receivers.first(where: { r in r.ids.contains { !$0.isEmpty && uid.contains($0) } }) {
      return match.name
    }
    let all = names(s)
    return all.count == 1 ? all[0] : nil
  }

  /// The rows: the wired outputs, then each AirPlay receiver, the one playing checked, then the
  /// Sound settings' list for anything else.
  static func rows(_ s: Seen) -> [MenuRow] {
    var rows: [MenuRow] = []
    for d in s.devices where !d.airPlay {
      rows.append(MenuRow(kind: "item", text: d.name, checked: d.uid == s.current, link: link("uid", d.uid)))
    }
    let airPlay = s.devices.first(where: \.airPlay)
    let onAirPlay = airPlay != nil && airPlay?.uid == s.current
    let target = playing(s)
    if onAirPlay, target == nil, let airPlay {
      rows.append(MenuRow(kind: "item", text: "AirPlay", checked: true, link: link("uid", airPlay.uid)))
    }
    for name in names(s) {
      rows.append(MenuRow(kind: "item", text: name, subtitle: "AirPlay", checked: onAirPlay && name == target,
                          link: link("airplay", name)))
    }
    rows.append(MenuRow(kind: "item", text: "More outputs…", subtitle: s.routes ? "AirPlay nearby" : nil,
                        link: "noahsmac://output?picker=1"))
    return rows
  }

  static func link(_ name: String, _ value: String) -> String {
    var c = URLComponents()
    c.scheme = "noahsmac"
    c.host = "output"
    c.queryItems = [URLQueryItem(name: name, value: value)]
    return c.string ?? "noahsmac://output?picker=1"
  }

  /// What a noahsmac://output link asks for, given what's there now; nil for one that names
  /// nothing on the list.
  static func choice(_ url: URL, _ s: Seen) -> Choice? {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    if value("picker") != nil { return .picker }
    if let uid = value("uid") {
      return s.devices.first { $0.uid == uid }.map { .device($0.id) }
    }
    if let name = value("airplay") {
      guard names(s).contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
      if let device = s.devices.first(where: \.airPlay), playing(s)?.caseInsensitiveCompare(name) == .orderedSame {
        return .device(device.id)
      }
      return .picker
    }
    return nil
  }

  // MARK: CoreAudio

  private static func address(_ selector: AudioObjectPropertySelector,
                              _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }

  private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
  }

  private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var a = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : nil
  }

  /// The devices that play sound, as CoreAudio lists them, hidden ones left out.
  static func devices() -> [AudioDevice] {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var a = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.compactMap { id in
      var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
      var bytes: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0,
            number(id, kAudioDevicePropertyIsHidden) != 1,
            let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName)
      else { return nil }
      return AudioDevice(id: id, uid: uid, name: name, airPlay: number(id, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeAirPlay)
    }
  }

  static func currentUID() -> String? {
    number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
      .flatMap { string(AudioObjectID($0), kAudioDevicePropertyDeviceUID) }
  }

  /// Makes `id` the default output, as Sound settings does. False if CoreAudio refused.
  static func makeDefault(_ id: AudioObjectID) -> Bool {
    var a = address(kAudioHardwarePropertyDefaultOutputDevice)
    var value = id
    let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil,
                                            UInt32(MemoryLayout<AudioObjectID>.size), &value)
    if status != noErr { logLine("outputs: CoreAudio refused output \(id) (\(status))") }
    return status == noErr
  }
}

/// Keeps the receiver list while Controls is open: Bonjour browses for a minute and a half after
/// each ask, then stops, so nothing listens on the network while the popup is shut.
@MainActor
final class OutputsFeed {
  private let file = MenuFile(url: Outputs.file, tell: { Bar.trigger("noah_outputs") })
  private var browser: NWBrowser?
  private var receivers: [Receiver] = []
  private var stopAt = Date.distantPast
  private let detector = AVRouteDetector()

  /// noahsmac://outputs (Controls opened) and noahsmac://output?… (a row clicked).
  func handle(_ url: URL) {
    if url.host == "outputs" {
      browse()
      publish(force: true)
      return
    }
    let s = seen()
    switch Outputs.choice(url, s) {
    case .device(let id):
      _ = Outputs.makeDefault(id)
    case .picker:
      NSWorkspace.shared.open(Outputs.soundSettings)
    case nil:
      logLine("outputs: a link named an output that isn't on the list; ignored")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.publish(force: true) }
  }

  private func seen() -> Outputs.Seen {
    Outputs.Seen(devices: Outputs.devices(), current: Outputs.currentUID(), receivers: receivers,
                 known: LocalConfig.strings("airPlayReceivers") + remembered(), routes: detector.multipleRoutesDetected)
  }

  private func publish(force: Bool = false) {
    let s = seen()
    // What plays now is worth remembering under its name, for when it isn't announced.
    if let name = Outputs.playing(s) { remember([name]) }
    file.publish(Outputs.rows(s), force: force)
  }

  private func browse() {
    stopAt = .now + 90
    detector.isRouteDetectionEnabled = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 91) { [weak self] in self?.stopIfDone() }
    guard browser == nil else { return }
    let parameters = NWParameters()
    // Peer to peer raises awdl0, AirDrop's link, which awdl-guard keeps down (it freezes video
    // calls): the guard takes it down again seconds later, and the moon on the bar blinks to
    // AirDrop and back. So only while AirDrop is meant to be on anyway.
    parameters.includePeerToPeer = AirDrop.openUntil() != nil
    let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_airplay._tcp", domain: nil), using: parameters)
    let me = Host.current().localizedName ?? ""
    browser.browseResultsChangedHandler = { [weak self] results, _ in
      let found = results.compactMap { result -> Receiver? in
        guard case .service(let name, _, _, _) = result.endpoint, name != me else { return nil }
        var ids: [String] = []
        if case .bonjour(let txt) = result.metadata {
          ids = ["deviceid", "pi", "psi", "gid"].compactMap { txt[$0]?.lowercased() }
        }
        return Receiver(name: name, ids: ids)
      }
      MainActor.assumeIsolated { self?.found(found) }
    }
    browser.stateUpdateHandler = { state in
      if case .failed(let error) = state { logLine("outputs: Bonjour browsing failed (\(error))") }
    }
    browser.start(queue: .main)
    self.browser = browser
  }

  private func found(_ list: [Receiver]) {
    let sorted = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    guard sorted != receivers else { return }
    receivers = sorted
    remember(sorted.map(\.name))
    publish()
  }

  private func stopIfDone() {
    guard Date.now >= stopAt else { return }
    browser?.cancel()
    browser = nil
    receivers = []
    detector.isRouteDetectionEnabled = false
  }

  private func remembered() -> [String] {
    guard let data = try? Data(contentsOf: Outputs.remembered),
          let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
    return names
  }

  private func remember(_ names: [String]) {
    let old = remembered()
    let all = Array(Set(old + names)).sorted()
    guard Set(all) != Set(old), let data = try? JSONEncoder().encode(all) else { return }
    try? data.write(to: Outputs.remembered, options: .atomic)
  }
}
