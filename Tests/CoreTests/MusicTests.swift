import Darwin
import Foundation
import Testing
@testable import Core

private func report(_ tab: String = "a", playing: Bool = true, title: String = "봄날", artist: String = "BTS - Topic", position: Double = 30, duration: Double = 200,
                    rate: Double = 1, music: Bool = true, image: String = "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg") -> SongReport {
    SongReport(key: "k", tab: tab, playing: playing, title: title, artist: artist, image: image, position: position, duration: duration, rate: rate, music: music)
}

private let now = Date(timeIntervalSince1970: 10_000)

@Test func startAndEndComeFromThePosition() throws {
    let song = try #require(report().song(now: now))
    #expect(song.title == "봄날" && song.artist == "BTS" && song.image != nil)
    #expect(song.start == now - 30 && song.end == now + 170)
    let fast = try #require(report(rate: 2).song(now: now))
    #expect(fast.start == now - 15 && fast.end == now + 85)
    #expect(try #require(report(duration: 0).song(now: now)).end == nil) // live stream
    let radio = try #require(report(position: 1.2e8, duration: 1.3e8).song(now: now)) // a stream that has run for years
    #expect(radio.start == now && radio.end == nil)
    var board = SongBoard()
    for after in [0.0, 60, 120] { _ = board.receive(report(position: 1.2e8 + after, duration: 0), videos: false, now: now + after) }
    let heard = board.current(now: now + 120)
    #expect(heard?.start == now)
    #expect(report(playing: false).song(now: now) == nil)
    #expect(report(title: " ").song(now: now) == nil)
    #expect(report(position: .nan).song(now: now) == nil)
    let long = try #require(report(title: String(repeating: "👨‍👩‍👧", count: 100)).song(now: now))
    #expect(long.title.utf16.count <= 128 && long.title.allSatisfy { $0 == "👨‍👩‍👧" })
    #expect(try #require(report(title: "봄").song(now: now)).title.utf16.count == 2)
    for bad in ["http://i.ytimg.com/a", "https://evil.com/i.ytimg.com", "https://i.ytimg.com.evil.com/a", "https://evilgoogleusercontent.com/a", "file:///a"] {
        #expect(try #require(report(image: bad).song(now: now)).image == nil, "\(bad)")
    }
}

@Test func onlyClutterLeavesTheTitle() {
    for (title, tidy) in [("STELLIVE - FANFARE! [Official MV]", "STELLIVE - FANFARE!"), ("[MV] IU(아이유) _ Through the Night(밤편지)", "IU(아이유) _ Through the Night(밤편지)"),
                          ("Never Gonna Give You Up (Official Video) (4K Remaster)", "Never Gonna Give You Up"), ("【東方】Bad Apple!! ＰＶ【影絵】", "【東方】Bad Apple!! ＰＶ【影絵】"),
                          ("Lemon【ＭＶ】", "Lemon"), ("Song (Live Video)", "Song (Live Video)"), ("Song ()", "Song ()"), ("[MV]", "[MV]")] {
        #expect(SongReport.tidy(title) == tidy)
    }
}

@Test func onlyVideoIDsBecomeLinks() throws {
    for (id, kept) in [("dQw4w9WgXcQ", true), ("dQw4w9WgXcQ&list=RD", false), ("a/b?c=d&e=f", false), ("가나다라마바사아자차카", false), ("", false)] {
        var report = report()
        report.id = id
        let song = try #require(report.song(now: now))
        #expect((song.id == id) == kept)
        #expect((DiscordLink.activity(song)["args"] as? [String: [String: Any]])?["activity"]?["buttons"] == nil || kept)
    }
}

@Test func theTabThatStartedLastWins() throws {
    var board = SongBoard()
    func hear(_ report: SongReport, _ after: Double, videos: Bool = false) -> Bool { board.receive(report, videos: videos, now: now + after) }
    func song(_ after: Double) -> PlayingSong? { board.current(now: now + after) }
    #expect(board.expiry == nil && hear(report(), 0))
    let first = song(0)
    #expect(first != nil && hear(report(position: 46), 15) && song(15) == first) // a one-second wobble is ignored
    #expect(hear(report(position: 100), 16) && song(16)?.start == now - 84) // seek
    #expect(hear(report("b", title: "Another song"), 17) && hear(report(position: 102), 18) && song(18)?.title == "Another song")
    #expect(hear(report("b", playing: false), 19) && song(19)?.title == "봄날")
    #expect(!hear(report("c", music: false), 20) && hear(report("c", music: false), 20, videos: true) && song(20) != nil)
}

@Test func silenceClearsTheSongAtItsEndOrAfterTwoMinutes() {
    var board = SongBoard()
    func hear(_ report: SongReport) -> Bool { board.receive(report, videos: false, now: now) }
    func song(_ after: Double) -> PlayingSong? { board.current(now: now + after) }
    #expect(hear(report(position: 150)) && board.expiry == now + 55) // 50 seconds left
    #expect(song(54) != nil && song(56) == nil && board.expiry == nil)
    #expect(hear(report(duration: 0)) && board.expiry == now + SongBoard.patience) // live stream
    #expect(song(SongBoard.patience + 1) == nil)
}

@Test func bodyIsReadOnlyWhenComplete() {
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\ncontent-length: 4\r\n".utf8)) == nil)
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\ncontent-length: 4\r\n\r\nab".utf8)) == nil)
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\nabcdef".utf8)) == Data("abcd".utf8))
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\nContent-Length: -4\r\n\r\nab".utf8)) == Data())
    #expect(MusicPresence.body(of: Data("GET / HTTP/1.1\r\n\r\n".utf8)) == Data())
}

/// A fake Discord. Records each activity it gets, and nil when a connection closes.
private final class FakeDiscord: @unchecked Sendable {
    let folder = "/tmp/wr-\(UUID().uuidString.prefix(8))"
    private let server = socket(AF_UNIX, SOCK_STREAM, 0), lock = NSLock()
    private var list: [[String: Any]?] = []
    var seen: [[String: Any]?] { lock.withLock { list } }

    init() throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: (folder + "/discord-ipc-0").utf8) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        try #require(bound == 0 && listen(server, 4) == 0)
        Thread.detachNewThread { [self] in
            while case let client = accept(server, nil, nil), client >= 0 { Thread.detachNewThread { [self] in serve(client) } }
        }
    }

    private func serve(_ client: Int32) {
        while true {
            var head = [UInt8](repeating: 0, count: 8)
            guard recv(client, &head, 8, MSG_WAITALL) == 8 else { close(client); return lock.withLock { list.append(nil) } }
            var body = [UInt8](repeating: 0, count: Int(head[4]) | Int(head[5]) << 8)
            recv(client, &body, body.count, MSG_WAITALL)
            let message = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any]
            if let args = message?["args"] as? [String: Any] { lock.withLock { list.append(args["activity"] as? [String: Any]) } }
            let answer = [UInt8](DiscordLink.frame(1, Data((head[0] == 0 ? #"{"evt":"READY"}"# : #"{"evt":null,"data":{"name":"YouTube"}}"#).utf8)))
            send(client, answer, answer.count, 0)
        }
    }

    func stop() { close(server); try? FileManager.default.removeItem(atPath: folder) }
}

@Test func reportsShowAndClearTheSongOnDiscord() async throws {
    let discord = try FakeDiscord()
    defer { discord.stop() }
    let (socket, port) = try loopback(), key = String(repeating: "k", count: 64)
    defer { close(socket) }
    let setting = Setting(.init(app: "42", key: key, videos: false)), folder = discord.folder
    let ended = Task.detached { MusicPresence(folder: folder) { setting.value }.run(on: socket, quiet: 6) }
    func post(_ body: [String: Any]) async throws -> Int {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return (try await URLSession.shared.data(for: request).1 as! HTTPURLResponse).statusCode
    }
    func wait(_ count: Int) async throws { for _ in 0..<60 where discord.seen.count < count { try await Task.sleep(for: .milliseconds(100)) } }
    var song: [String: Any] = ["key": key, "tab": "t", "playing": true, "music": true, "title": "봄날", "artist": "BTS", "position": 30, "duration": 200, "rate": 1,
                               "image": "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg", "id": "abc-efgh_jk"]
    #expect(try await post(song.merging(["key": "x"]) { $1 }) == 403)
    #expect(try await post(["key": key]) == 403)
    #expect(try await post(song.merging(["music": false]) { $1 }) == 202)
    #expect(try await post(song) == 204)
    try await wait(1)
    let first = try #require(discord.seen.first ?? nil)
    #expect(first["type"] as? Int == 2 && first["name"] as? String == "YouTube" && first["details"] as? String == "봄날" && first["state"] as? String == "BTS")
    #expect(first["assets"] as? [String: String] == ["large_image": "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg"])
    #expect(first["buttons"] as? [[String: String]] == [["label": "Listen along", "url": "https://www.youtube.com/watch?v=abc-efgh_jk"]])
    let times = try #require(first["timestamps"] as? [String: Int])
    #expect((199...201).contains(times["end"]! - times["start"]!) && abs(times["start"]! + 30 - Int(Date().timeIntervalSince1970)) <= 2)

    for position in [120, 60, 90] { song["position"] = position; #expect(try await post(song) == 204) } // fast seeking keeps the connection and updates once
    try await wait(2)
    #expect(discord.seen.count == 2 && discord.seen[1] != nil)
    #expect(try await post(["key": key, "tab": "t", "playing": false]) == 204) // pause
    try await wait(3)
    #expect(discord.seen.count == 3 && discord.seen[2] == nil)
    #expect(try await post(song) == 204)
    setting.value = nil // turned off in the settings
    #expect(try await post(song) == 403)
    setting.value = .init(app: "42", key: key, videos: false)
    #expect(try await post(["key": key, "tab": "t", "playing": false]) == 204)
    song["position"] = 199 // Safari crashed with one second left
    let count = discord.seen.count
    #expect(try await post(song) == 204)
    try await wait(count + 1)
    #expect(discord.seen.last! != nil)
    try await Task.sleep(for: .seconds(4))
    try await wait(count + 2)
    #expect(discord.seen.last! == nil)
    await ended.value // ends by itself when quiet
}

private final class Setting: @unchecked Sendable {
    private let lock = NSLock()
    private var current: MusicPresence.Source?
    var value: MusicPresence.Source? { get { lock.withLock { current } } set { lock.withLock { current = newValue } } }
    init(_ value: MusicPresence.Source) { current = value }
}

/// Opens a socket that only this Mac can reach, as launchd does.
private func loopback() throws -> (Int32, UInt16) {
    let server = socket(AF_INET, SOCK_STREAM, 0)
    var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, size) == 0 && listen(server, 8) == 0 && getsockname(server, $0, &size) == 0 }
    }
    try #require(bound)
    return (server, UInt16(bigEndian: address.sin_port))
}

@Test func missingSettingsShowNothing() throws {
    let name = "youtube-discord-test-\(UUID().uuidString)", settings = try #require(UserDefaults(suiteName: name))
    defer { settings.removePersistentDomain(forName: name) }
    settings.set("k", forKey: "key")
    #expect(MusicPresence.Source(settings: settings) == nil)
    settings.set(" 123456789012345678 ", forKey: "app")
    #expect(MusicPresence.Source(settings: settings) == .init(app: "123456789012345678", key: "k", videos: false))
}
