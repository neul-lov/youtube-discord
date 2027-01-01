import Foundation

/// What is playing on YouTube now
struct PlayingSong: Equatable, Sendable {
    var title: String
    var artist: String?
    var image: String?
    /// Video ID, used for the link that friends can open
    var id: String?
    var start: Date
    /// Live streams have no end.
    var end: Date?
}

/// A report from the user script (browser/youtube-discord.user.js)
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
        // A live stream has no length, or has been running for months. Count from when listening began.
        let isLive = !(length > 0 && length < 1e7 && position < 1e7), start = isLive ? now : now - position / rate
        // Channels that YouTube makes itself are called "Artist - Topic".
        let artist = Self.clean(artist.map { name in name.count > 8 && name.hasSuffix(" - Topic") ? String(name.dropLast(8)) : name.count > 4 && name.hasSuffix("VEVO") ? String(name.dropLast(4)) : name })
        return PlayingSong(title: title, artist: artist, image: image.flatMap(Self.picture), id: id.flatMap(Self.video), start: start,
                           end: isLive ? nil : start + length / rate)
    }

    /// Drops brackets that say nothing about the song, such as "[Official MV]" or "(4K Remaster)". Keeps them if they hold any other word.
    static func tidy(_ title: String) -> String {
        let noise: Set = ["official", "music", "video", "audio", "mv", "m/v", "pv", "lyric", "lyrics", "visualizer", "visualiser", "clip", "hd", "hq", "4k", "uhd", "remaster", "remastered",
                          "공식", // Korean: official, music video (two forms)
                          "뮤직비디오", "뮤비"]
        let text = title.replacing(/\s*[\(\[（［【]([^\(\)\[\]（）［］【】]*)[\)\]）］】]/) { match in
            let words = match.1.precomposedStringWithCompatibilityMapping.lowercased().split(separator: /[\s,·|]+/).map(String.init)
            return !words.isEmpty && words.allSatisfy(noise.contains) ? "" : String(match.0)
        }.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? title : text
    }

    /// Discord accepts 2 to 128 characters only.
    private static func clean(_ text: String?) -> String? {
        guard var text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        while text.utf16.count > 128 { text.removeLast() }
        return text.utf16.count < 2 ? text + "\u{200B}" : text
    }

    /// Lets nothing but a video ID into the link, so no playlist or tracking values.
    private static func video(_ id: String) -> String? {
        id.utf8.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } ? id : nil
    }

    /// Passes on only YouTube's public image addresses.
    private static func picture(_ address: String) -> String? {
        guard address.utf8.count <= 300, let url = URL(string: address), url.scheme == "https", let host = url.host(),
              host == "i.ytimg.com" || host.hasSuffix(".googleusercontent.com") else { return nil }
        return address
    }
}

/// Collects what each tab plays and picks one.
struct SongBoard {
    /// The script reports a closed tab, but not a Safari crash or a sleeping Mac. So while a song plays it reports every minute, and silence this long means it stopped.
    static let patience: TimeInterval = 130
    private var tabs: [String: (song: PlayingSong, began: Date, seen: Date)] = [:]

    private static func expiry(_ tab: (song: PlayingSong, began: Date, seen: Date)) -> Date {
        min(tab.seen + patience, tab.song.end.map { $0 + 5 } ?? .distantFuture)
    }

    /// When to clear next if no more reports come
    var expiry: Date? { tabs.values.map(Self.expiry).min() }

    /// Returns false, and keeps nothing, for a video that should not be shown.
    mutating func receive(_ report: SongReport, videos: Bool, now: Date) -> Bool {
        guard var song = report.song(now: now), videos || report.music == true else {
            tabs[report.tab] = nil
            return !report.playing
        }
        let old = tabs[report.tab]
        // Still the same live stream
        if let old, old.song.end == nil, song.end == nil, (old.song.id, old.song.title) == (song.id, song.title) { song.start = old.song.start }
        // Delivery time makes the start wobble a little. Keep the old value unless it was a real seek.
        if let old, abs(old.song.start.timeIntervalSince(song.start)) < 2,
           abs((old.song.end ?? .distantPast).timeIntervalSince(song.end ?? .distantPast)) < 2 {
            (song.start, song.end) = (old.song.start, old.song.end)
        }
        guard old != nil || tabs.count < 50 else { return false }
        tabs[report.tab] = (song, old?.began ?? now, now)
        return true
    }

    /// With several tabs playing, the one that started last
    mutating func current(now: Date) -> PlayingSong? {
        tabs = tabs.filter { Self.expiry($0.value) > now }
        return tabs.values.max { $0.began < $1.began }?.song
    }
}
