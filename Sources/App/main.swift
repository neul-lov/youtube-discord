import AppKit
import SwiftUI

// A small settings window; closing it quits the app. The helper (Sources/Helper), started by launchd, does the actual work.
let app = NSApplication.shared
app.setActivationPolicy(.regular)

/// The helper that scripts/install.sh registered. Turning it off also closes the port, and it stays off after a restart.
enum Helper {
    static let label = "local.youtube-discord", plist = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist").path
    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plist) }
    static var isOn: Bool { launchctl("print", "gui/\(getuid())/\(label)") }

    static func set(_ on: Bool) {
        let user = "gui/\(getuid())"
        if on {
            launchctl("enable", "\(user)/\(label)")
            launchctl("bootstrap", user, plist)
        } else {
            launchctl("disable", "\(user)/\(label)")
            launchctl("bootout", "\(user)/\(label)")
        }
    }

    @discardableResult private static func launchctl(_ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

struct SettingsView: View {
    @State private var isOn = Helper.isOn
    @AppStorage("videos") private var videos = false
    @AppStorage("app") private var id = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding { isOn } set: { Helper.set($0); isOn = Helper.isOn }) {
                    Text("Show YouTube songs on Discord")
                    Text("Your profile shows the title, thumbnail and progress bar of the song playing on YouTube in Safari.")
                }
                Toggle(isOn: $videos) {
                    Text("Also show videos that are not songs")
                    Text("When off, videos that are clearly not songs, such as reactions, lectures and news, are left out. A change applies the next time you play or pause. Unlisted and private videos are always hidden.")
                }.disabled(!isOn)
            }
            .disabled(!Helper.isInstalled)
            Section {
                TextField(text: $id, prompt: Text("Numeric ID")) {
                    Text("Discord application ID")
                    Text("The number of your own application from the Discord developer portal.")
                }
            } footer: {
                Helper.isInstalled ? Text("You can close this window. A small helper wakes up only while you listen.") : Text("Not installed yet. Run scripts/install.sh.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let delegate = Delegate()
app.delegate = delegate
let menu = NSMenu(), item = NSMenuItem(), edit = NSMenuItem()
item.submenu = NSMenu()
item.submenu?.addItem(withTitle: String(localized: "Quit YouTube Discord"), action: #selector(NSApplication.terminate), keyEquivalent: "q")
edit.submenu = NSMenu(title: String(localized: "Edit"))
edit.submenu?.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste), keyEquivalent: "v")
edit.submenu?.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll), keyEquivalent: "a")
menu.items = [item, edit]
app.mainMenu = menu

let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
window.title = String(localized: "YouTube Discord")
window.styleMask = [.titled, .closable, .miniaturizable]
if let at = CommandLine.arguments.firstIndex(of: "--picture"), CommandLine.arguments.count > at + 1, let view = window.contentView {
    // For development: saves a picture of the window without showing it.
    app.setActivationPolicy(.prohibited)
    window.appearance = NSAppearance(named: .aqua)
    RunLoop.main.run(until: Date() + 0.5)
    if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: CommandLine.arguments[at + 1]))
    }
    exit(0)
}
window.center()
window.makeKeyAndOrderFront(nil)
app.activate()
app.run()
