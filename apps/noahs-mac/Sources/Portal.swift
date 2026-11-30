// The owner portal. It runs as its own service under the nbportal user (the secure-pages
// design in ~/coding/noahbrauner), on 127.0.0.1:4400, and `tailscale serve` puts it at this
// Mac's tailnet name. This app only checks it and opens it; it never serves it. The tailnet
// name is read from Tailscale, never written here, since this repo is public.
//
// On a Mac that doesn't serve it (a laptop), `portalHost` in local/config.json names the
// tailnet machine that does (`noahs-mac-studio`), and the portal is checked and opened there.
import Foundation

struct PortalStatus: Sendable {
  enum Local: Sendable { case unknown, up, down }
  var local: Local = .unknown
  var tailscaleRunning: Bool?
  var host: String? // the tailnet name, without the trailing dot
  /// The portal is on another Mac (`portalHost`), not this one.
  var remote = false

  var url: URL? {
    guard tailscaleRunning == true, let host else { return nil }
    return URL(string: "https://\(host)/")
  }

  var summary: String {
    let name = host.map { String($0.split(separator: ".").first ?? Substring($0)) } ?? "this Mac"
    switch (local, tailscaleRunning) {
    case (.unknown, _), (_, nil): return "Checking"
    case (_, false) where remote: return "Tailscale is off, so \(name) can't be reached"
    case (.down, _): return remote ? "Not responding on \(name)" : "Not responding on this Mac"
    case (.up, false): return "Running, but Tailscale is off"
    case (.up, true): return "Running at \(name)"
    }
  }
}

@MainActor
final class Portal {
  private(set) var status = PortalStatus()
  var onChange: (() -> Void)?
  private var checking = false

  func refresh() {
    guard !checking else { return }
    checking = true
    Task {
      let fresh = await Self.check()
      status = fresh
      checking = false
      onChange?()
    }
  }

  nonisolated private static func check() async -> PortalStatus {
    if let other = LocalConfig.string("portalHost") { return await checkRemote(other) }
    async let local = checkLocal()
    async let tailscale = run("/usr/local/bin/tailscale", ["status", "--json", "--peers=false"])
    var status = PortalStatus()
    status.local = await local ? .up : .down
    if let data = await tailscale,
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
      status.tailscaleRunning = json["BackendState"] as? String == "Running"
      if let me = json["Self"] as? [String: Any], let name = me["DNSName"] as? String, !name.isEmpty {
        status.host = name.hasSuffix(".") ? String(name.dropLast()) : name
      }
    } else {
      status.tailscaleRunning = false
    }
    return status
  }

  /// The portal on the tailnet machine `name` (its Tailscale host name): found among this Mac's
  /// peers, and answering at its tailnet address. This Mac's own name means the portal is here.
  nonisolated private static func checkRemote(_ name: String) async -> PortalStatus {
    var status = PortalStatus()
    status.remote = true
    guard let data = await run("/usr/local/bin/tailscale", ["status", "--json"]),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      status.tailscaleRunning = false
      status.host = name
      return status
    }
    status.tailscaleRunning = json["BackendState"] as? String == "Running"
    let me = json["Self"] as? [String: Any]
    let peers = (json["Peer"] as? [String: [String: Any]]).map { Array($0.values) } ?? []
    let match = ([me].compactMap { $0 } + peers).first { ($0["HostName"] as? String)?.lowercased() == name.lowercased() }
    guard let dns = match?["DNSName"] as? String, !dns.isEmpty else {
      status.host = name
      status.local = .down
      return status
    }
    status.host = dns.hasSuffix(".") ? String(dns.dropLast()) : dns
    if let me, (me["HostName"] as? String)?.lowercased() == name.lowercased() {
      status.remote = false
      status.local = await checkLocal() ? .up : .down
      return status
    }
    guard status.tailscaleRunning == true else { return status }
    status.local = await answers(URL(string: "https://\(status.host!)/")!) ? .up : .down
    return status
  }

  nonisolated private static func checkLocal() async -> Bool {
    await answers(URL(string: "http://127.0.0.1:4400/")!)
  }

  /// Whether `url` answers at all (anything under 500), within 3 s here or 6 s over the tailnet.
  nonisolated private static func answers(_ url: URL) async -> Bool {
    var request = URLRequest(url: url)
    request.timeoutInterval = url.host == "127.0.0.1" ? 3 : 6
    request.cachePolicy = .reloadIgnoringLocalCacheData
    guard let (_, response) = try? await URLSession.shared.data(for: request),
          let http = response as? HTTPURLResponse else { return false }
    return http.statusCode < 500
  }

  /// Runs a command and returns its output, or nil if it failed.
  nonisolated private static func run(_ path: String, _ args: [String]) async -> Data? {
    await withCheckedContinuation { continuation in
      DispatchQueue.global().async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
          continuation.resume(returning: nil)
          return
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        continuation.resume(returning: process.terminationStatus == 0 ? data : nil)
      }
    }
  }
}
