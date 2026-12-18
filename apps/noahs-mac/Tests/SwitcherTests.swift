// The user switcher's and the sound outputs' tests: which records are people, who is signed in,
// the rows the bar draws and the links they carry, and how CoreAudio's outputs and the AirPlay
// receivers merge into one list. All from invented records and devices; nothing here reads this
// Mac's accounts or audio, or switches anything.
import Foundation
import ImageIO

extension Tester {
  func switcherTests() async {
    let records = [
      Users.Record(name: "wren", uid: "501", fullName: "Wren Marlow", shell: "/bin/zsh"),
      Users.Record(name: "juniper", uid: "502", fullName: "Juniper Kestrel", shell: "/bin/zsh"),
      Users.Record(name: "_mbsetupuser", uid: "248", fullName: "Setup User", shell: "/bin/bash"),
      Users.Record(name: "kiosk", uid: "503", fullName: "", shell: "/bin/zsh"),
      Users.Record(name: "daemonish", uid: "504", fullName: "A Service", shell: "/usr/bin/false"),
      Users.Record(name: "hidden", uid: "505", fullName: "Hidden Admin", shell: "/bin/zsh", hidden: "1"),
      Users.Record(name: "nobody", uid: "-2", fullName: "Unprivileged User", shell: "/usr/bin/false"),
      Users.Record(name: "odd", uid: "not a number"),
    ]

    await test("users: people only, sorted by full name, a missing full name falls back to the short one") {
      let list = Users.accounts(records, console: ["wren"])
      equal(list.map(\.name), ["juniper", "kiosk", "wren"])
      equal(list.first { $0.name == "kiosk" }?.fullName, "kiosk")
      equal(list.map(\.signedIn), [false, false, true])
    }

    await test("users: signed in means a console session, not a Terminal or ssh one") {
      let entries: [(user: String, line: String, type: Int32)] = [
        ("wren", "console", Int32(USER_PROCESS)), ("juniper", "ttys003", Int32(USER_PROCESS)),
        ("kiosk", "console", Int32(DEAD_PROCESS)), ("", "console", Int32(USER_PROCESS)),
        ("juniper", "console", Int32(LOGIN_PROCESS)),
      ]
      equal(Users.console(entries), ["wren"])
    }

    await test("users: this account first and checked, the others with their links, then the login window") {
      let rows = Users.rows(Users.accounts(records, console: ["juniper"]), me: "wren")
      equal(rows.map(\.text), ["Switch user", "Wren Marlow", "Juniper Kestrel", "kiosk", "", "Login Window…",
                               "Users & Groups Settings…"])
      equal(rows[1].checked, true)
      equal(rows[1].enabled, false)
      equal(rows[1].link, nil)
      equal(rows[2].subtitle, "signed in")
      equal(rows[3].subtitle, nil)
      equal(rows[2].link, "noahsmac://switch-user?name=juniper")
      equal(rows[5].link, "noahsmac://login-window")
      // Alone on the Mac: says so, and the login window is still there.
      let alone = Users.rows(Users.accounts([records[0]], console: []), me: "wren")
      equal(alone.map(\.kind), ["section", "item", "info", "separator", "item", "item"])
    }

    await test("users: a switch link reaches only another person on the list") {
      let accounts = Users.accounts(records, console: [])
      func target(_ link: String) -> String? { Users.target(URL(string: link)!, among: accounts, me: "wren")?.name }
      equal(target(Users.link("juniper")), "juniper")
      equal(target("noahsmac://switch-user?name=wren"), nil) // this account
      equal(target("noahsmac://switch-user?name=_mbsetupuser"), nil) // a service account
      equal(target("noahsmac://switch-user?name=root"), nil)
      equal(target("noahsmac://switch-user"), nil)
      equal(target("noahsmac://login-window?name=juniper"), nil)
      // A name that needs escaping survives the link.
      let odd = [Account(name: "a b&c", fullName: "Odd", uid: 600)]
      equal(Users.target(URL(string: Users.link("a b&c"))!, among: odd, me: "wren")?.name, "a b&c")
    }

    await test("users: each picture becomes a round PNG in the cache, named by its content; old ones go") {
      let dir = scratch.appending(path: "user-pictures")
      try? FileManager.default.removeItem(at: dir)
      // A 4 by 2 picture, solid red: the PNG is its middle square, round.
      let red = CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      red.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
      red.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
      let out = NSMutableData()
      let destination = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)!
      CGImageDestinationAddImage(destination, red.makeImage()!, nil)
      equal(CGImageDestinationFinalize(destination), true)
      var wren = Account(name: "wren", fullName: "Wren Marlow", uid: 501, picture: out as Data)
      let kiosk = Account(name: "kiosk", fullName: "kiosk", uid: 503)
      let first = Users.cachePictures([wren, kiosk], in: dir)
      equal(Array(first.keys), ["wren"])
      let path = first["wren"]!
      equal(URL(fileURLWithPath: path).lastPathComponent, "wren-\(Users.fingerprint(out as Data)).png")
      let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!, 0, nil)!
      equal(image.width, 36)
      equal(image.height, 36)
      // The corner is clear and the middle is the picture.
      let pixels = CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8, bytesPerRow: 36 * 4,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      pixels.draw(image, in: CGRect(x: 0, y: 0, width: 36, height: 36))
      let bytes = pixels.data!.assumingMemoryBound(to: UInt8.self)
      equal(bytes[3], 0)
      let middle = (18 * 36 + 18) * 4
      equal(bytes[middle] > 200 && bytes[middle + 1] < 40 && bytes[middle + 3] == 255, true)
      // The rows carry the paths; an account with no picture has none.
      let rows = Users.rows([wren, kiosk], me: "wren", pictures: first)
      equal(rows[1].image, path)
      equal(rows[2].image, nil)
      // A new picture is a new file, and the old one goes.
      wren.picture = out as Data + Data([0])
      let second = Users.cachePictures([wren], in: dir)
      equal(second["wren"] == path, false)
      equal(try! FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(),
            [URL(fileURLWithPath: second["wren"]!).lastPathComponent])
    }

    let speakers = AudioDevice(id: 73, uid: "BuiltInSpeakerDevice", name: "Studio Speakers")
    let display = AudioDevice(id: 83, uid: "4C2D0B73-HDMI", name: "Loft Display")
    let airPlay = AudioDevice(id: 98, uid: "d063f8f1-d6db-414d-a5e7-d5e31d27f74d-4735-Audio", name: "AirPlay", airPlay: true)
    let tide = Receiver(name: "Tide Room", ids: ["d063f8f1-d6db-414d-a5e7-d5e31d27f74d", "aa:bb:cc:dd:ee:ff"])
    let harbor = Receiver(name: "Harbor", ids: ["11111111-2222-3333-4444-555555555555"])
    func summary(_ s: Outputs.Seen) -> [String] {
      Outputs.rows(s).map { ($0.checked ? "* " : "") + $0.text + ($0.subtitle.map { " · " + $0 } ?? "") }
    }

    await test("outputs: wired ones as CoreAudio lists them, receivers after, the Sound settings last") {
      let s = Outputs.Seen(devices: [display, speakers], current: speakers.uid, receivers: [harbor], known: ["Tide Room"])
      equal(summary(s), ["Loft Display", "* Studio Speakers", "Harbor · AirPlay", "Tide Room · AirPlay", "More outputs…"])
      let rows = Outputs.rows(s)
      equal(rows[1].link, "noahsmac://output?uid=BuiltInSpeakerDevice")
      equal(rows[2].link, "noahsmac://output?airplay=Harbor")
      equal(rows[3].link, "noahsmac://output?airplay=Tide%20Room")
      equal(rows[4].link, "noahsmac://output?picker=1")
    }

    await test("outputs: CoreAudio's AirPlay device becomes the receiver it plays to, matched by its UID") {
      let s = Outputs.Seen(devices: [speakers, airPlay], current: airPlay.uid, receivers: [harbor, tide], routes: true)
      equal(summary(s), ["Studio Speakers", "Harbor · AirPlay", "* Tide Room · AirPlay", "More outputs… · AirPlay nearby"])
      equal(Outputs.playing(s), "Tide Room")
    }

    await test("outputs: unannounced, the only receiver known is the one playing; with two, it says AirPlay") {
      // The HomePod over a direct link: not announced, named only in the settings.
      var s = Outputs.Seen(devices: [speakers, airPlay], current: airPlay.uid, known: ["Tide Room"])
      equal(summary(s), ["Studio Speakers", "* Tide Room · AirPlay", "More outputs…"])
      s.known = ["Tide Room", "Harbor"]
      equal(summary(s), ["Studio Speakers", "* AirPlay", "Tide Room · AirPlay", "Harbor · AirPlay", "More outputs…"])
      // Nothing known at all: still one checked AirPlay row.
      s.known = []
      equal(summary(s), ["Studio Speakers", "* AirPlay", "More outputs…"])
      // Not playing: the AirPlay device left over checks nothing.
      s = Outputs.Seen(devices: [speakers, airPlay], current: speakers.uid, known: ["Tide Room"])
      equal(summary(s), ["* Studio Speakers", "Tide Room · AirPlay", "More outputs…"])
    }

    await test("outputs: a receiver announced and in the settings is listed once, whatever its case") {
      let s = Outputs.Seen(devices: [speakers], current: speakers.uid, receivers: [tide], known: ["tide room", "Tide Room", ""])
      equal(Outputs.names(s), ["Tide Room"])
    }

    await test("outputs: picking goes through CoreAudio when it can, else to the Sound settings") {
      func choice(_ link: String, _ s: Outputs.Seen) -> Outputs.Choice? { Outputs.choice(URL(string: link)!, s) }
      var s = Outputs.Seen(devices: [speakers, airPlay], current: speakers.uid, receivers: [harbor, tide])
      equal(choice(Outputs.link("uid", "BuiltInSpeakerDevice"), s), .device(73))
      equal(choice("noahsmac://output?uid=gone", s), nil)
      // The AirPlay device plays to Tide Room: picking it is CoreAudio's; Harbor needs macOS's picker.
      equal(choice(Outputs.link("airplay", "Tide Room"), s), .device(98))
      equal(choice(Outputs.link("airplay", "Harbor"), s), .picker)
      equal(choice("noahsmac://output?airplay=Nowhere", s), nil)
      equal(choice("noahsmac://output?picker=1", s), .picker)
      // No AirPlay device in CoreAudio's list (nothing played to yet): the picker.
      s.devices = [speakers]
      equal(choice(Outputs.link("airplay", "Tide Room"), s), .picker)
    }
  }
}
