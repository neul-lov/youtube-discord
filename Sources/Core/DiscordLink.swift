import Darwin
import Foundation

/// 이 맥에서 켜져 있는 디스코드 앱에 듣는 노래를 알린다. 디스코드가 다른 앱용으로 열어 둔 로컬 소켓(Rich Presence)만 쓴다.
/// 계정 정보는 읽거나 저장하지 않는다. 연결을 끊으면 디스코드가 표시를 지운다.
final class DiscordLink {
    private var socket: Int32 = -1
    private var song: PlayingSong?
    private var shownApp = ""
    private let folder: String

    init(folder: String = NSTemporaryDirectory()) { self.folder = folder }
    deinit { close() }

    /// 지금 듣는 노래를 알린다. 건너뛰거나 곡이 바뀌면 연결을 그대로 두고 내용만 바꾼다. 디스코드가 꺼져 있으면 false이고, 다시 부르면 다시 해 본다.
    /// app은 사용자가 디스코드 개발자 페이지에서 만든 자기 애플리케이션의 ID다.
    @discardableResult
    func show(_ song: PlayingSong?, app: String) -> Bool {
        if socket >= 0, !isAlive() { close() }
        if song == self.song, song == nil || app == shownApp { return true }
        if song == nil || app != shownApp { close() }
        guard let song else { return true }
        guard socket >= 0 || (connect() && send(0, ["v": 1, "client_id": app]) && reply()?["evt"] as? String == "READY"),
              set(Self.activity(song)) else {
            close()
            return false
        }
        (self.song, shownApp) = (song, app)
        return true
    }

    func close() {
        if socket >= 0 { Darwin.close(socket) }
        socket = -1
        song = nil
    }

    /// type 2는 '듣는 중'이다. 시작과 끝 시각이 있으면 디스코드가 재생바를 그린다.
    static func activity(_ song: PlayingSong) -> [String: Any] {
        var times = ["start": Int(song.start.timeIntervalSince1970)]
        if let end = song.end { times["end"] = Int(end.timeIntervalSince1970) }
        var activity: [String: Any] = ["type": 2, "name": "YouTube", "details": song.title, "status_display_type": 2, "timestamps": times]
        if let artist = song.artist { activity["state"] = artist }
        if let image = song.image { activity["assets"] = ["large_image": image] }
        if let id = song.id { activity["buttons"] = [["label": "따라 듣기", "url": "https://www.youtube.com/watch?v=\(id)"]] }
        return ["cmd": "SET_ACTIVITY", "nonce": UUID().uuidString, "args": ["pid": Int(getpid()), "activity": activity] as [String: Any]]
    }

    /// 디스코드가 받아들이면 true
    private func set(_ activity: [String: Any]) -> Bool {
        guard send(1, activity), let answer = reply() else { return false }
        return answer["evt"] as? String != "ERROR"
    }

    private func connect() -> Bool {
        for number in 0..<10 {
            let path = folder + (folder.hasSuffix("/") ? "" : "/") + "discord-ipc-\(number)"
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let fits = withUnsafeMutableBytes(of: &address.sun_path) { buffer in
                guard path.utf8.count < buffer.count else { return false }
                buffer.copyBytes(from: path.utf8)
                return true
            }
            guard fits else { return false }
            let new = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard new >= 0 else { return false }
            var on: Int32 = 1, limit = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(new, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
            setsockopt(new, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(new, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            _ = fcntl(new, F_SETFD, FD_CLOEXEC) // 뒤에 켜는 프로그램이 연결을 물려받아 표시가 남지 않게 한다.
            let result = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(new, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            if result == 0 { socket = new; return true }
            Darwin.close(new)
        }
        return false
    }

    /// 쌓인 메시지를 처리하고 연결이 살아 있는지 본다.
    private func isAlive() -> Bool {
        while true {
            var byte: UInt8 = 0
            let count = recv(socket, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
            if count < 0 { return errno == EAGAIN || errno == EINTR }
            guard count > 0, let (kind, body) = receive(), kind != 2 else { return false }
            if kind == 3, !write(4, body) { return false }
        }
    }

    private func reply() -> [String: Any]? {
        for _ in 0..<10 {
            guard let (kind, body) = receive() else { return nil }
            if kind == 1 { return try? JSONSerialization.jsonObject(with: body) as? [String: Any] }
            if kind != 3 || !write(4, body) { return nil }
        }
        return nil
    }

    private func send(_ kind: UInt32, _ message: [String: Any]) -> Bool {
        guard let body = try? JSONSerialization.data(withJSONObject: message) else { return false }
        return write(kind, body)
    }

    /// 종류(4바이트)와 길이(4바이트), 그다음 내용. 숫자는 리틀 엔디언이다.
    static func frame(_ kind: UInt32, _ body: Data) -> Data {
        var data = Data()
        for value in [kind, UInt32(body.count)] { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        return data + body
    }

    private func write(_ kind: UInt32, _ body: Data) -> Bool {
        let data = [UInt8](Self.frame(kind, body))
        var sent = 0
        while sent < data.count {
            let count = data[sent...].withUnsafeBytes { Darwin.send(socket, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { return false }
            sent += count
        }
        return true
    }

    private func receive() -> (UInt32, Data)? {
        guard let head = read(8) else { return nil }
        let numbers = head.withUnsafeBytes { ($0.loadUnaligned(as: UInt32.self), $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        let size = Int(UInt32(littleEndian: numbers.1))
        guard size <= 1 << 20, let body = read(size) else { return nil }
        return (UInt32(littleEndian: numbers.0), Data(body))
    }

    private func read(_ size: Int) -> [UInt8]? {
        var data = [UInt8](repeating: 0, count: size), got = 0
        while got < size {
            let count = data[got...].withUnsafeMutableBytes { recv(socket, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { return nil }
            got += count
        }
        return data
    }
}
