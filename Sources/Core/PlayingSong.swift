import Foundation

/// 유튜브에서 지금 듣는 것
struct PlayingSong: Equatable, Sendable {
    var title: String
    var artist: String?
    var image: String?
    /// 영상 ID. 친구가 누르면 열릴 주소를 만든다.
    var id: String?
    var start: Date
    /// 생방송에는 끝이 없다.
    var end: Date?
}

/// 브라우저의 스크립트(browser/youtube-discord.user.js)가 보내는 소식
struct SongReport: Decodable {
    var key: String
    var tab: String
    var playing: Bool
    var title: String?
    var artist: String?
    var image: String?
    var id: String?
    var position: Double?
    var duration: Double?
    var rate: Double?
    var music: Bool?

    func song(now: Date) -> PlayingSong? {
        guard playing, let title = Self.clean(title.map(Self.tidy)), let position, position.isFinite, position >= 0 else { return nil }
        let length = duration ?? 0, rate = max(rate ?? 1, 0.1)
        // 생방송은 길이가 없거나 몇 달이 넘기도 한다. 듣기 시작한 때부터 센다.
        let isLive = !(length > 0 && length < 1e7 && position < 1e7), start = isLive ? now : now - position / rate
        // 유튜브가 저절로 만든 채널은 '가수 - Topic'이다.
        let artist = Self.clean(artist.map { name in name.count > 8 && name.hasSuffix(" - Topic") ? String(name.dropLast(8)) : name.count > 4 && name.hasSuffix("VEVO") ? String(name.dropLast(4)) : name })
        return PlayingSong(title: title, artist: artist, image: image.flatMap(Self.picture), id: id.flatMap(Self.video), start: start,
                           end: isLive ? nil : start + length / rate)
    }

    /// '[Official MV]', '(4K Remaster)'처럼 노래 이름과 상관없는 괄호를 뺀다. 다른 말이 하나라도 섞여 있으면 둔다.
    static func tidy(_ title: String) -> String {
        let noise: Set = ["official", "music", "video", "audio", "mv", "m/v", "pv", "lyric", "lyrics", "visualizer", "visualiser", "clip", "hd", "hq", "4k", "uhd", "remaster", "remastered",
                          "공식", "뮤직비디오", "뮤비"]
        let text = title.replacing(/\s*[\(\[（［【]([^\(\)\[\]（）［］【】]*)[\)\]）］】]/) { match in
            let words = match.1.precomposedStringWithCompatibilityMapping.lowercased().split(separator: /[\s,·|]+/).map(String.init)
            return !words.isEmpty && words.allSatisfy(noise.contains) ? "" : String(match.0)
        }.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? title : text
    }

    /// 디스코드는 2~128자만 받는다.
    private static func clean(_ text: String?) -> String? {
        guard var text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        while text.utf16.count > 128 { text.removeLast() }
        return text.utf16.count < 2 ? text + "\u{200B}" : text
    }

    /// 영상 ID 말고 다른 것(재생목록, 추적용 값)은 주소에 들어가지 못하게 한다.
    private static func video(_ id: String) -> String? {
        id.utf8.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } ? id : nil
    }

    /// 유튜브의 공개 그림 주소만 넘긴다.
    private static func picture(_ address: String) -> String? {
        guard address.utf8.count <= 300, let url = URL(string: address), url.scheme == "https", let host = url.host(),
              host == "i.ytimg.com" || host.hasSuffix(".googleusercontent.com") else { return nil }
        return address
    }
}

/// 탭마다 듣는 것을 모아 하나를 고른다.
struct SongBoard {
    /// 탭을 닫으면 스크립트가 알리지만, 사파리가 갑자기 꺼지거나 맥이 잠들면 못 알린다. 그래서 스크립트는 듣는 동안 1분마다 아직 듣고 있다고 알린다.
    static let patience: TimeInterval = 130
    private var tabs: [String: (song: PlayingSong, began: Date, seen: Date)] = [:]

    private static func expiry(_ tab: (song: PlayingSong, began: Date, seen: Date)) -> Date {
        min(tab.seen + patience, tab.song.end.map { $0 + 5 } ?? .distantFuture)
    }

    /// 소식이 더 없으면 다음에 지울 때
    var expiry: Date? { tabs.values.map(Self.expiry).min() }

    /// 알리지 않을 영상이면 적지 않고 false를 돌려준다.
    mutating func receive(_ report: SongReport, videos: Bool, now: Date) -> Bool {
        guard var song = report.song(now: now), videos || report.music == true else {
            tabs[report.tab] = nil
            return !report.playing
        }
        let old = tabs[report.tab]
        // 같은 생방송을 계속 듣고 있다.
        if let old, old.song.end == nil, song.end == nil, (old.song.id, old.song.title) == (song.id, song.title) { song.start = old.song.start }
        // 소식이 오가는 시간 때문에 시작한 때가 조금씩 흔들린다. 건너뛴 것이 아니면 전의 값을 그대로 둔다.
        if let old, abs(old.song.start.timeIntervalSince(song.start)) < 2,
           abs((old.song.end ?? .distantPast).timeIntervalSince(song.end ?? .distantPast)) < 2 {
            (song.start, song.end) = (old.song.start, old.song.end)
        }
        guard old != nil || tabs.count < 50 else { return false }
        tabs[report.tab] = (song, old?.began ?? now, now)
        return true
    }

    /// 여러 탭에서 들으면 나중에 튼 것
    mutating func current(now: Date) -> PlayingSong? {
        tabs = tabs.filter { Self.expiry($0.value) > now }
        return tabs.values.max { $0.began < $1.began }?.song
    }
}
