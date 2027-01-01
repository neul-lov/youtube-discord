import Darwin
import Foundation

/// Shows the YouTube song playing in this Mac's browser on this Mac's Discord.
/// Trusts only reports with the right secret, and stores nothing about what was played.
public final class MusicPresence {
    public struct Source: Equatable, Sendable {
        /// Discord application ID
        public var app: String
        /// The secret that was put in the script
        public var key: String
        /// Also show videos that are not songs.
        public var videos: Bool

        public init(app: String, key: String, videos: Bool) { (self.app, self.key, self.videos) = (app, key, videos) }

        /// Nil without an ID or a secret
        public init?(settings: UserDefaults) {
            guard let key = settings.string(forKey: "key"), let app = settings.string(forKey: "app")?.trimmingCharacters(in: .whitespaces),
                  app.wholeMatch(of: /[0-9]{17,20}/) != nil else { return nil }
            self.init(app: app, key: key, videos: settings.bool(forKey: "videos"))
        }
    }

    /// Discord accepts five updates in 20 seconds. This gap stays within that however fast someone skips.
    private static let gap: TimeInterval = 4
    /// Exits after this much quiet. It must be over 10 seconds, because launchd delays the restart of a program that ends sooner than that.
    public static let quiet: TimeInterval = 20

    private let link: DiscordLink
    private let source: () -> Source?
    private var board = SongBoard()

    /// source is read on every report. If it is nil, the song is cleared and the report dropped.
    public init(folder: String = NSTemporaryDirectory(), source: @escaping () -> Source?) {
        link = DiscordLink(folder: folder)
        self.source = source
    }

    /// Sleeps until a report arrives on the open socket, and only then tells Discord. Returns once nothing plays and it is quiet.
    /// Discord clears the song when the connection closes, so the connection has to stay open while a song plays.
    public func run(on socket: Int32, quiet: TimeInterval = MusicPresence.quiet) {
        var heard = Date(), sent = Date.distantPast, due: Date?
        while true {
            let next = due ?? board.expiry ?? heard + quiet
            var ready = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
            let count = poll(&ready, 1, Int32(max(0, min(next.timeIntervalSinceNow, 3600)) * 1000) + 1)
            if count < 0, errno != EINTR { break }
            if count > 0 {
                guard ready.revents & Int16(POLLIN) != 0 else { break }
                let client = accept(socket, nil, nil)
                if client >= 0, serve(client) {
                    heard = Date()
                    due = due ?? max(heard + 0.3, sent + Self.gap)
                }
            }
            let now = Date()
            if due == nil, let expiry = board.expiry, expiry <= now { due = now }
            if let time = due, time <= now {
                due = nil
                sent = now
                let source = source(), song = source == nil ? nil : board.current(now: now)
                link.show(song, app: source?.app ?? "")
            }
            if due == nil, board.expiry == nil, now.timeIntervalSince(heard) >= quiet { break }
        }
        link.close()
    }

    /// True for a report with the right secret. Answers 204 for a song to show and 202 for a video the settings leave out.
    private func serve(_ client: Int32) -> Bool {
        defer { close(client) }
        var on: Int32 = 1, limit = timeval(tv_sec: 1, tv_usec: 0)
        _ = fcntl(client, F_SETFL, 0)
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var status = "403 Forbidden"
        defer {
            let answer = Array("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            send(client, answer, answer.count, 0)
        }
        guard let report = Self.read(client).flatMap({ try? JSONDecoder().decode(SongReport.self, from: $0) }),
              let source = source(), source.key.count >= 32, report.key == source.key, report.tab.utf8.count <= 64 else { return false }
        status = board.receive(report, videos: source.videos, now: Date()) ? "204 No Content" : "202 Accepted"
        return true
    }

    private static func read(_ client: Int32) -> Data? {
        var data = Data(), part = [UInt8](repeating: 0, count: 1 << 14)
        let end = Date() + 2
        while data.count < 1 << 14, Date() < end {
            let count = recv(client, &part, part.count, 0)
            guard count > 0 else { return nil }
            data += part[..<count]
            if let body = body(of: data) { return body }
        }
        return nil
    }

    /// The body of a complete POST request, or nil if more is still to come
    static func body(of request: Data) -> Data? {
        guard let end = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: request[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        guard lines[0].hasPrefix("POST ") else { return Data() }
        let length = lines.first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = request[end.upperBound...]
        return body.count >= length ? Data(body.prefix(max(length, 0))) : nil
    }
}
