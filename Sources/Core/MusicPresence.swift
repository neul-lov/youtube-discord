import Darwin
import Foundation

/// 맥의 브라우저에서 듣는 유튜브 노래를 이 맥의 디스코드에 알린다.
/// 비밀값이 맞는 소식만 믿는다. 들은 것을 저장하지 않는다.
public final class MusicPresence {
    public struct Source: Equatable, Sendable {
        /// 디스코드 애플리케이션 ID
        public var app: String
        /// 스크립트에 넣은 비밀값
        public var key: String
        /// 음악이 아닌 영상도 알린다.
        public var videos: Bool

        public init(app: String, key: String, videos: Bool) { (self.app, self.key, self.videos) = (app, key, videos) }

        /// ID나 비밀값이 없으면 nil이다.
        public init?(settings: UserDefaults) {
            guard let key = settings.string(forKey: "key"), let app = settings.string(forKey: "app")?.trimmingCharacters(in: .whitespaces),
                  app.wholeMatch(of: /[0-9]{17,20}/) != nil else { return nil }
            self.init(app: app, key: key, videos: settings.bool(forKey: "videos"))
        }
    }

    /// 디스코드는 20초에 다섯 번까지만 받는다. 마구 건너뛰어도 넘지 않게 사이를 둔다.
    private static let gap: TimeInterval = 4
    /// 멈춘 뒤 이만큼 조용하면 끝난다. launchd는 켠 지 10초 안에 끝난 프로그램을 늦게 다시 켜므로 그보다 길어야 한다.
    public static let quiet: TimeInterval = 20

    private let link: DiscordLink
    private let source: () -> Source?
    private var board = SongBoard()

    /// source는 소식이 올 때마다 읽는다. nil이면 표시를 지우고 소식을 버린다.
    public init(folder: String = NSTemporaryDirectory(), source: @escaping () -> Source?) {
        link = DiscordLink(folder: folder)
        self.source = source
    }

    /// 이미 열린 소켓으로 소식이 올 때까지 잠들어 있다가, 올 때만 디스코드에 알린다. 들을 것이 없어 조용해지면 돌아온다.
    /// 디스코드는 연결이 끊기면 표시를 지우므로, 노래가 나오는 동안에는 이 연결을 쥐고 있어야 한다.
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

    /// 비밀값이 맞는 소식이면 true. 알릴 노래면 204, 설정에 따라 알리지 않을 영상이면 202로 답한다.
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

    /// POST로 다 온 내용. 아직 덜 왔으면 nil
    static func body(of request: Data) -> Data? {
        guard let end = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: request[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        guard lines[0].hasPrefix("POST ") else { return Data() }
        let length = lines.first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = request[end.upperBound...]
        return body.count >= length ? Data(body.prefix(max(length, 0))) : nil
    }
}
