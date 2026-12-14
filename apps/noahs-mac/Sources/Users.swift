// Fast User Switching, as Control Center's user menu does it: the Mac's people (Open Directory's
// local node), which of them are signed in (the console sessions in utmpx), and a switch to one of
// them or to the login window. The switch is the login window's own: login.framework's
// SACSwitchToUser and SACSwitchToLoginWindow, the calls the old CGSession tool made and Control
// Center still makes, looked up when used so a macOS without them only loses the switch. Nothing
// here asks for, sees or keeps a password: the login window asks, as it always does.
//
// The bar draws the list (items/users.lua) from users.json, rows like the moon's menu
// (MenuExport.swift), and every row's noahsmac:// link comes back here (App.swift).
import AppKit
import OpenDirectory

struct Account: Equatable, Sendable {
  var name: String // the short name, as the login window and utmpx know it
  var fullName: String
  var uid: uid_t
  var signedIn = false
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
      return Account(name: r.name, fullName: full, uid: uid, signedIn: console.contains(r.name))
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
  static func rows(_ accounts: [Account], me: String) -> [MenuRow] {
    var rows = [MenuRow(kind: "section", text: "Switch user")]
    let mine = accounts.filter { $0.name == me }
    let others = accounts.filter { $0.name != me }
    for a in mine {
      rows.append(MenuRow(kind: "item", text: a.fullName, subtitle: "this account", checked: true, enabled: false))
    }
    for a in others {
      rows.append(MenuRow(kind: "item", text: a.fullName, subtitle: a.signedIn ? "signed in" : nil,
                          link: link(a.name)))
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
                  kODAttributeTypeUserShell, "dsAttrTypeNative:IsHidden"]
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
      return Record(name: name, uid: uid, fullName: first(r, kODAttributeTypeFullName),
                    shell: first(r, kODAttributeTypeUserShell), hidden: first(r, "dsAttrTypeNative:IsHidden"))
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

  // MARK: The switch

  nonisolated(unsafe) private static let login = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY)

  private static func call<T>(_ name: String, as: T.Type) -> T? {
    guard let login, let symbol = dlsym(login, name) else { return nil }
    return unsafeBitCast(symbol, to: T.self)
  }

  /// A key login.framework exports (LFCFUserNameKey and the like), or its known value.
  private static func key(_ symbol: String, _ fallback: String) -> String {
    guard let login, let pointer = dlsym(login, symbol) else { return fallback }
    return (pointer.assumingMemoryBound(to: CFString?.self).pointee as String?) ?? fallback
  }

  /// To the login window, with every session kept running. False when macOS refused or has no
  /// such call.
  @discardableResult
  static func loginWindow() -> Bool {
    typealias Call = @convention(c) () -> Int32
    guard let switchTo = call("SACSwitchToLoginWindow", as: Call.self) else {
      logLine("users: this macOS has no SACSwitchToLoginWindow")
      return false
    }
    let result = switchTo()
    if result != 0 { logLine("users: the login window refused the switch (\(result))") }
    return result == 0
  }

  /// Straight to `account`'s session, or its login prompt when it isn't signed in. SACSwitchToUser
  /// takes the user's attributes as a dictionary; when it refuses, the login window comes up
  /// instead, with every account on it, so the click still gets there in one more.
  static func switchTo(_ account: Account) {
    typealias Call = @convention(c) (CFDictionary) -> Int32
    if let switchTo = call("SACSwitchToUser", as: Call.self) {
      let attributes: NSDictionary = [
        key("LFCFUserNameKey", "UserName"): account.name,
        key("LFCFUserIDKey", "UserID"): NSNumber(value: account.uid),
        key("LFCFUserLongNameKey", "UserLongName"): account.fullName,
      ]
      let result = switchTo(attributes)
      if result == 0 { return }
      logLine("users: switching to \(account.name) was refused (\(result)); showing the login window")
    }
    loginWindow()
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
      file.publish(Users.rows(Users.current(), me: NSUserName()), force: true)
    case "switch-user":
      guard let account = Users.target(url, among: Users.current(), me: NSUserName()) else {
        logLine("users: a link named an account that isn't another person on this Mac; ignored")
        return
      }
      Users.switchTo(account)
    case "login-window":
      Users.loginWindow()
    case "users-settings":
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension")!)
    default:
      break
    }
  }
}
