import Core
import Darwin
import Foundation

// The helper that shows YouTube songs on Discord. It has no window and never polls.
// launchd listens on 127.0.0.1:41755 and starts it when the user script reports something. It exits after 20 quiet seconds without a song.
//   YouTubeDiscordHelper <settings domain> [Discord socket folder]
let arguments = CommandLine.arguments
var sockets = UnsafeMutablePointer<Int32>.allocate(capacity: 1), count = 0 // launchd replaces it with its own.
// The helper lives inside the app, so the app's settings are its own, and suiteName returns nil for a program's own name.
guard arguments.count > 1, let settings = arguments[1] == Bundle.main.bundleIdentifier ? .standard : UserDefaults(suiteName: arguments[1]),
      launch_activate_socket("Listener", &sockets, &count) == 0, count > 0 else {
    print("This program is started by launchd.")
    exit(1)
}
MusicPresence(folder: arguments.count > 2 ? arguments[2] : NSTemporaryDirectory()) { MusicPresence.Source(settings: settings) }.run(on: sockets[0])
