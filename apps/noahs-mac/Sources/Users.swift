// Fast User Switching, as far as an app may do it: the Mac's people (Open Directory's local node)
// with their account pictures, which of them are signed in (the console sessions in utmpx), and the
// switch to the login window, every session kept running.
//
// Straight to one person's session isn't for apps: login.framework's SACSwitchToUser reaches the
// login window's SessionAgent over its private interface, which takes only callers holding the
// com.apple.private.sessionagent.spi entitlement (Control Center has it; an app of ours can't, as
// macOS kills any binary that claims a private entitlement without Apple's signature). Without it
// the call fails with 22 (EINVAL) before the login window hears it. SACSwitchToLoginWindow is on
// the public interface: the login window comes up (on this account, as macOS's own "Login
// Window…" does), and the person is picked there. So the bar's rows have Hammerspoon press that
// person's button in Control Center's own Fast User Switching panel (BarUsers.switch in its
// init.lua), and come here only when that fails. Nothing here asks for, sees or keeps a password.
//
// The bar draws the list (items/users.lua) from users.json, rows like the moon's menu
// (MenuExport.swift), the pictures as small round PNGs in the bar's cache, and every row's
// noahsmac:// link comes back here (App.swift).
import AppKit
import ImageIO
import OpenDirectory

struct Account: Equatable, Sendable {
  var name: String // the short name, as the login window and utmpx know it
  var fullName: String
  var uid: uid_t
  var signedIn = false
  /// The account's picture as Open Directory keeps it (JPEGPhoto), or the file its Picture names.
  var picture: Data?
}

enum Users {
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Noah's Mac/users.json")

  /// A user record as Open Directory gives it, before it is judged a person or a service.
  struct Record: Equatable, Sendable {
    var name: String
    var uid: String
    var fullName: String?
    var shell: String?
    var hidden: String?
    var picture: Data?
  }

  /// The people among the records: uid 500 and up, no service account (an underscore name, a shell
  /// that can't log in, or one hidden from the login window), sorted by full name, each marked
  /// signed in when `console` has them.
  static func accounts(_ records: [Record], console: Set<String>) -> [Account] {
    let noLogin: Set = ["/usr/bin/false", "/sbin/nologin", "/usr/sbin/nologin", "/bin/false"]
    let list = records.compactMap { r -> Account? in
      guard let uid = uid_t(r.uid), uid >= 500, uid < 0xFFFF_FFFE, !r.name.hasPrefix("_"),
            !noLogin.contains(r.shell ?? ""), !["1", "yes", "true"].contains(r.hidden?.lowercased() ?? "") else { return nil }
      let full = r.fullName.flatMap { $0.isEmpty ? nil : $0 } ?? r.name
      return Account(name: r.name, fullName: full, uid: uid, signedIn: console.contains(r.name), picture: r.picture)
    }
    return list.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
  }

  /// The users with a console session: utmpx's USER_PROCESS entries on the line "console", one per
  /// person signed in through the login window (Terminal and ssh sessions have their own lines).
  static func console(_ entries: [(user: String, line: String, type: Int32)]) -> Set<String> {
    Set(entries.filter { $0.type == Int32(USER_PROCESS) && $0.line == "console" && !$0.user.isEmpty }.map(\.user))
  }

  /// The rows the bar draws: this account first, checked; every other person, with whether they
  /// are signed in; then the login window and the Users & Groups settings.
  /// `pictures` are the PNGs drawn from the accounts' pictures, by short name.
  static func rows(_ accounts: [Account], me: String, pictures: [String: String] = [:]) -> [MenuRow] {
    var rows = [MenuRow(kind: "section", text: "Switch user")]
    let mine = accounts.filter { $0.name == me }
    let others = accounts.filter { $0.name != me }
    for a in mine {
      rows.append(MenuRow(kind: "item", text: a.fullName, subtitle: "this account", checked: true, enabled: false,
                          image: pictures[a.name]))
    }
    for a in others {
      rows.append(MenuRow(kind: "item", text: a.fullName, subtitle: a.signedIn ? "signed in" : nil,
                          link: link(a.name), image: pictures[a.name]))
    }
    if others.isEmpty { rows.append(MenuRow(kind: "info", text: "No other accounts on this Mac")) }
    rows.append(MenuRow(kind: "separator"))
    rows.append(MenuRow(kind: "item", text: "Login Window…", link: "noahsmac://login-window"))
    rows.append(MenuRow(kind: "item", text: "Users & Groups Settings…", link: "noahsmac://users-settings"))
    return rows
  }

  static func link(_ name: String) -> String {
    var c = URLComponents()
    c.scheme = "noahsmac"
    c.host = "switch-user"
    c.queryItems = [URLQueryItem(name: "name", value: name)]
    return c.string ?? "noahsmac://login-window"
  }

  /// The account a noahsmac://switch-user link names, only if it is another person on this Mac: a
  /// link can't send the login window to a name the list doesn't offer.
  static func target(_ url: URL, among accounts: [Account], me: String) -> Account? {
    guard url.host == "switch-user",
          let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "name" })?.value
    else { return nil }
    return accounts.first { $0.name == name && $0.name != me }
  }

  // MARK: This Mac

  /// The people on this Mac now.
  static func current() -> [Account] {
    accounts(records(), console: console(utmpx()))
  }

  static func records() -> [Record] {
    let wanted = [kODAttributeTypeRecordName, kODAttributeTypeUniqueID, kODAttributeTypeFullName,
                  kODAttributeTypeUserShell, "dsAttrTypeNative:IsHidden", kODAttributeTypeJPEGPhoto,
                  kODAttributeTypePicture]
    guard let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes)),
          let query = try? ODQuery(node: node, forRecordTypes: kODRecordTypeUsers, attribute: nil,
                                   matchType: ODMatchType(kODMatchAny), queryValues: nil,
                                   returnAttributes: wanted, maximumResults: 0),
          let found = try? query.resultsAllowingPartial(false) as? [ODRecord] else {
      logLine("users: Open Directory didn't list the local users")
      return []
    }
    func first(_ r: ODRecord, _ attribute: String) -> String? {
      (try? r.values(forAttribute: attribute))?.first as? String
    }
    return found.compactMap { r in
      guard let name = r.recordName, let uid = first(r, kODAttributeTypeUniqueID) else { return nil }
      // The picture Users & Groups shows: the photo stored in the record, else the file it names.
      let photo = (try? r.values(forAttribute: kODAttributeTypeJPEGPhoto))?.first as? Data
      let file = first(r, kODAttributeTypePicture).flatMap { FileManager.default.contents(atPath: $0) }
      return Record(name: name, uid: uid, fullName: first(r, kODAttributeTypeFullName),
                    shell: first(r, kODAttributeTypeUserShell), hidden: first(r, "dsAttrTypeNative:IsHidden"),
                    picture: photo ?? file)
    }
  }

  static func utmpx() -> [(user: String, line: String, type: Int32)] {
    var out: [(user: String, line: String, type: Int32)] = []
    setutxent()
    defer { endutxent() }
    while let entry = getutxent() {
      var e = entry.pointee
      let user = withUnsafeBytes(of: &e.ut_user) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      let line = withUnsafeBytes(of: &e.ut_line) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      out.append((user, line, Int32(e.ut_type)))
    }
    return out
  }

  // MARK: Pictures

  /// The bar's cache, where the pictures go as PNGs it can draw.
  static let pictures = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Caches/sketchybar/users")

  /// Each account's picture as a round PNG of `pixels` (the bar draws it at half that, for Retina),
  /// by short name. A file's name carries a hash of the picture, so a new picture is a new path
  /// and the bar, which draws a path it has seen from memory, shows the new one. Old ones go.
  static func cachePictures(_ accounts: [Account], in dir: URL = pictures, pixels: Int = 36) -> [String: String] {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var out: [String: String] = [:]
    var keep = Set<String>()
    for a in accounts {
      guard let data = a.picture, !data.isEmpty else { continue }
      let file = dir.appending(path: "\(a.name)-\(fingerprint(data)).png")
      if !FileManager.default.fileExists(atPath: file.path) {
        guard let png = round(data, pixels: pixels) else { continue }
        do { try png.write(to: file, options: .atomic) } catch {
          logLine("users: couldn't write \(file.path) (\(error.localizedDescription))")
          continue
        }
      }
      out[a.name] = file.path
      keep.insert(file.lastPathComponent)
    }
    for old in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where !keep.contains(old) {
      try? FileManager.default.removeItem(at: dir.appending(path: old))
    }
    return out
  }

  /// FNV-1a, enough to tell one picture from the next.
  static func fingerprint(_ data: Data) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in data { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return String(h, radix: 16)
  }

  /// The picture filling a circle of `pixels` across (cropped to its middle square), as PNG.
  static func round(_ data: Data, pixels: Int) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let side = CGFloat(min(image.width, image.height))
    let crop = CGRect(x: (CGFloat(image.width) - side) / 2, y: (CGFloat(image.height) - side) / 2, width: side, height: side)
    guard let square = image.cropping(to: crop) else { return nil }
    let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
    context.interpolationQuality = .high
    context.addEllipse(in: bounds)
    context.clip()
    context.draw(square, in: bounds)
    guard let round = context.makeImage() else { return nil }
    let out = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, round, nil)
    return CGImageDestinationFinalize(destination) ? out as Data : nil
  }

  // MARK: The switch

  nonisolated(unsafe) private static let login = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY)

  /// To the login window, with every session kept running. False when macOS refused or has no
  /// such call.
  @discardableResult
  static func loginWindow() -> Bool {
    typealias Call = @convention(c) () -> Int32
    guard let login, let symbol = dlsym(login, "SACSwitchToLoginWindow") else {
      logLine("users: this macOS has no SACSwitchToLoginWindow")
      return false
    }
    let result = unsafeBitCast(symbol, to: Call.self)()
    if result != 0 { logLine("users: the login window refused the switch (\(result))") }
    return result == 0
  }
}

/// users.json for the bar, written each time it asks (noahsmac://users, when the pill opens), and
/// the switch links.
@MainActor
final class UsersFeed {
  private let file = MenuFile(url: Users.file, tell: { Bar.trigger("noah_users") })

  func handle(_ url: URL) {
    switch url.host {
    case "users":
      let accounts = Users.current()
      file.publish(Users.rows(accounts, me: NSUserName(), pictures: Users.cachePictures(accounts)), force: true)
    case "switch-user":
      guard let account = Users.target(url, among: Users.current(), me: NSUserName()) else {
        logLine("users: a link named an account that isn't another person on this Mac; ignored")
        return
      }
      // Their session or login prompt is one click from here: see the top of this file.
      logLine("users: to the login window for \(account.name)")
      Users.loginWindow()
    case "login-window":
      Users.loginWindow()
    case "users-settings":
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension")!)
    default:
      break
    }
  }
}
