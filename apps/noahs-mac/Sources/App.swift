// Noah's Mac: a menu bar app for the things this Mac does for me. The room's lights and
// automations (through noah-os's `noah room`, Room.swift), the portal's status and link,
// AirDrop on for a while (the awdl-guard job keeps it off otherwise), and the Lilac Moon
// wallpaper following the sun or held at one time of day.
import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private static var shared: AppDelegate?

  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    shared = delegate
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
  }

  private var statusItem: NSStatusItem!
  private let portal = Portal()
  private let room = RoomFeed(cli: RoomCLI.configured())
  private let menuFile = MenuFile()
  private let outputs = OutputsFeed()
  private let users = UsersFeed()
  private var barGuard: BarGuard?
  private var roomScenes: RoomScenes?
  private var scenesTriedAt: Date?
  /// The scenes whose hotkeys are taken already.
  private var hotkeysRegistered: Set<String> = []
  private var iconKey = ""
  /// The native menu's items above Quit while it's open, and what they show.
  private var menuItems: [NSMenuItem] = []
  private var shown: Shown?

  /// Everything the menu shows, so the open native menu is rebuilt only when it changed.
  private struct Shown: Equatable {
    var room: RoomMenu
    var dots: [String: [String]]?
    var others: [MenuRow]
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    // The bar draws the moon and the menu; this item would only sit under it, so it shows only
    // while the guard finds the bar down or missing.
    statusItem.isVisible = Bar.sketchybar == nil
    let menu = NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false
    statusItem.menu = menu
    updateIcon()

    let barGuard = BarGuard(job: "gui/\(getuid())/org.nix-community.home.sketchybar", world: .live)
    barGuard.onDown = { [weak self] down in self?.statusItem.isVisible = down }
    self.barGuard = barGuard
    repeating(BarGuard.interval, tolerance: 1) { Task { await AppDelegate.shared?.barGuard?.check() } }

    portal.onChange = { [weak self] in self?.menuChanged() }
    portal.refresh()

    room.onChange = { [weak self] in
      guard let self else { return }
      if roomScenes == nil { loadScenes() }
      registerHotkeys()
      updateIcon()
      menuChanged()
    }
    room.start()
    Termination.onSignal { AppDelegate.shared?.room.stop() }

    // The icon and the menu follow AirDrop's real state and the wallpaper, which can change
    // without this app (the guard job closing a window when it ends).
    repeating(3, tolerance: 1) {
      AppDelegate.shared?.updateIcon()
      AppDelegate.shared?.menuChanged()
    }
    repeating(60, tolerance: 10) { AppDelegate.shared?.portal.refresh() }
  }

  /// A timer on the main run loop; `tolerance` lets macOS fire it with others to save wakeups.
  private func repeating(_ interval: TimeInterval, tolerance: TimeInterval, _ body: @escaping @MainActor @Sendable () -> Void) {
    let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated(body) }
    timer.tolerance = tolerance
  }

  func applicationWillTerminate(_ notification: Notification) {
    room.stop()
  }

  // MARK: Links

  /// noahsmac:// links from the bar (Bar.swift) and the native menu's own items.
  func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls where url.scheme == "noahsmac" { handle(url) }
  }

  @objc private func openLink(_ sender: NSMenuItem) {
    if let link = sender.representedObject as? String, let url = URL(string: link) { handle(url) }
  }

  private func handle(_ url: URL) {
    switch url.host {
    case "menu":
      freshen()
    case "portal":
      if let url = portal.status.url { NSWorkspace.shared.open(url) }
    case "copy-link":
      guard let url = portal.status.url else { return }
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(url.absoluteString, forType: .string)
    case "moon":
      barGuard?.hello()
      updateIcon(force: true)
      menuChanged(force: true)
    case "room":
      if let value = query(url, "do"), let action = RoomAction(value: value) { run(action) }
    case "airdrop":
      guard let minutes = query(url, "minutes").flatMap(Int.init) else { return }
      // Only the times the menu offers, so no link can keep the radio up for days.
      guard MenuExport.airDropMinutes.contains(minutes) else {
        logLine("airdrop: a link asked for \(minutes) minutes, which the menu doesn't offer; ignored")
        return
      }
      report(minutes > 0 ? AirDrop.turnOn(minutes: minutes) : AirDrop.turnOff())
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
        self?.updateIcon()
        self?.menuChanged()
      }
    case "outputs", "output":
      outputs.handle(url)
    case "users", "switch-user", "login-window", "users-settings":
      users.handle(url)
    case "wallpaper":
      guard let frame = query(url, "frame") else { return }
      if frame == "sun" {
        report(Wallpaper.followSun())
      } else if let i = Int(frame), Wallpaper.frames.indices.contains(i) {
        report(Wallpaper.hold(frame: i))
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.menuChanged() }
    default:
      break
    }
  }

  private func query(_ url: URL, _ name: String) -> String? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
  }

  /// The moon, unless AirDrop is on (radio waves). The moon takes the bars' color while they're
  /// on and fills with amber during wind down. The 3 s timer also catches the menu bar turning
  /// light or dark.
  private func updateIcon(force: Bool = false) {
    let airDrop = AirDrop.isUp
    let lightBar = statusItem.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
    let moon = RoomIcon.of(room.state, palette: roomScenes?.palette ?? [:], lightMenuBar: lightBar)
    let key = airDrop ? "airdrop" : "\(moon)"
    guard force || key != iconKey else { return }
    iconKey = key
    // The bar is always dark, so it gets the moon as a dark menu bar would show it.
    Bar.publish(RoomIcon.of(room.state, palette: roomScenes?.palette ?? [:]), airDrop: airDrop)
    let image: NSImage?
    if airDrop {
      image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Noah's Mac, AirDrop on")
      image?.isTemplate = true
    } else {
      image = RoomMenuItems.moon(moon)
    }
    statusItem.button?.image = image
  }

  // MARK: The menu

  /// What the menu shows now.
  private func current() -> Shown {
    let others = MenuExport.Others(portal: portal.status, airDropUntil: AirDrop.openUntil(), airDropUp: AirDrop.isUp,
                                   wallpaper: Wallpaper.current(), frames: Wallpaper.frames)
    return Shown(room: RoomMenu.build(room.state, now: .now, pageAvailable: roomPage != nil, scenes: roomScenes?.scenes),
                 dots: roomScenes?.dots,
                 others: MenuExport.otherRows(others, now: .now))
  }

  /// Something the menu shows may have changed: the bar's copy is written when it did (always
  /// when `force`), and the native menu, while open, rebuilt.
  private func menuChanged(force: Bool = false) {
    let now = current()
    if Bar.sketchybar != nil {
      menuFile.publish(MenuExport.roomRows(now.room, dots: now.dots) + now.others, force: force)
    }
    guard now != shown, let menu = statusItem.menu, let first = menuItems.first,
          let start = menu.items.firstIndex(of: first) else { return }
    menuItems.forEach(menu.removeItem)
    menuItems = items(now)
    shown = now
    for (offset, item) in menuItems.enumerated() { menu.insertItem(item, at: start + offset) }
  }

  /// The menu is opening (the native one, or the bar's, which opens noahsmac://menu): the portal
  /// is checked again, the room asked again if it isn't live and the scene colors read again, so
  /// it shows what's true now. Each answer publishes the menu again as it lands.
  private func freshen() {
    portal.refresh()
    room.poke()
    loadScenes()
  }

  func menuWillOpen(_ menu: NSMenu) {
    freshen()
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let now = current()
    menuItems = items(now)
    shown = now
    menuItems.forEach(menu.addItem)
    menu.addItem(.separator())
    let quit = NSMenuItem(title: "Quit Noah's Mac", action: #selector(quit), keyEquivalent: "q")
    quit.target = self
    menu.addItem(quit)
  }

  func menuDidClose(_ menu: NSMenu) {
    menuItems = []
    shown = nil
  }

  private func items(_ s: Shown) -> [NSMenuItem] {
    RoomMenuItems.make(s.room, dots: s.dots, target: self, selector: #selector(roomAction(_:)))
      + RoomMenuItems.items(s.others, target: self, selector: #selector(openLink(_:)))
  }

  // MARK: The room

  private var roomPage: URL? {
    portal.status.url?.appending(path: "portal/room/")
  }

  /// The scenes' colors from `noah room export --public`: when the room first answers, and again
  /// each time the menu opens (at most once a minute), so a room.yaml change shows up without a
  /// restart.
  private func loadScenes() {
    guard room.state.cliExists, scenesTriedAt.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true else { return }
    scenesTriedAt = .now
    Task {
      if case .ok(let data) = await room.cli.export(), let scenes = RoomScenes.decode(data) { roomScenes = scenes }
      registerHotkeys()
      updateIcon()
      menuChanged()
    }
  }

  /// ⌃⌥F and ⌃⌥W are taken from every other app only once `noah room` exists on this Mac, and
  /// ⌃⌥P once its export lists the Party scene.
  private func registerHotkeys() {
    guard room.state.cliExists else { return }
    for key in RoomMenu.topScenes(roomScenes?.scenes) where !hotkeysRegistered.contains(key) {
      guard let hotkey = RoomMenu.hotkeys[key] else { continue }
      hotkeysRegistered.insert(key)
      Hotkeys.register(hotkey) { AppDelegate.shared?.run(.scene(key)) }
    }
  }

  @objc private func roomAction(_ sender: NSMenuItem) {
    if let action = RoomMenuItems.action(of: sender) { run(action) }
  }

  /// A room action from a menu, a link or a hotkey. The room page needs only the portal; the
  /// rest need `noah room`, and without it do nothing, without an alert.
  private func run(_ action: RoomAction) {
    if action == .openPage {
      if let url = roomPage { NSWorkspace.shared.open(url) }
      return
    }
    guard room.state.cliExists else { return }
    if case .pickWakeTime(let tomorrow) = action {
      // After the menu has closed, so the picker's window takes the keys.
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        if let picked = WakePicker.ask(room.state.now?.wakeTime, tomorrow: tomorrow) {
          run(.wakeTime(picked.at, tomorrow: picked.tomorrow))
        }
      }
      return
    }
    Task { report(await room.perform(action)) }
  }

  @objc private func quit() {
    NSApp.terminate(nil)
  }

  private func report(_ problems: [String]) {
    guard !problems.isEmpty else { return }
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = "That didn't fully work"
    alert.informativeText = problems.joined(separator: "\n")
    alert.runModal()
  }
}
