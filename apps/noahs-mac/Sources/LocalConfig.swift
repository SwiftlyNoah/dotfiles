// Noah's own settings for this app, from ~/.dotfiles/local/config.json (the private repo; see
// local.example.json for the keys). Read when asked, so a pulled change applies on the next check.
import Foundation

enum LocalConfig {
  static let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".dotfiles/local/config.json")

  /// A non-empty string setting, or nil when it's missing, null or empty.
  static func string(_ key: String) -> String? {
    guard let data = try? Data(contentsOf: file),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let value = object[key] as? String, !value.isEmpty else { return nil }
    return value
  }

  /// A list of non-empty strings, or none when it's missing or isn't one.
  static func strings(_ key: String) -> [String] {
    guard let data = try? Data(contentsOf: file),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let list = object[key] as? [Any] else { return [] }
    return list.compactMap { $0 as? String }.filter { !$0.isEmpty }
  }
}
