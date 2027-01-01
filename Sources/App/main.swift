import AppKit
import SwiftUI

// 켜고 끄는 작은 설정 창. 창을 닫으면 끝난다. 실제로 알리는 일은 launchd가 깨우는 도우미(Sources/Helper)가 한다.
let app = NSApplication.shared
app.setActivationPolicy(.regular)

/// scripts/install.sh가 등록한 도우미. 꺼 두면 포트까지 닫히고, 맥을 다시 켜도 꺼져 있다.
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
                    Text("디스코드에 유튜브 노래 표시")
                    Text("사파리의 유튜브에서 듣는 노래의 제목, 썸네일, 재생바가 프로필에 뜹니다.")
                }
                Toggle(isOn: $videos) {
                    Text("노래가 아닌 영상도 모두 표시")
                    Text("끄면 리액션, 강의, 뉴스처럼 노래가 확실히 아닌 영상은 빠집니다. 바꾸면 다음에 재생하거나 멈출 때부터 적용됩니다. 일부 공개와 비공개 영상은 늘 숨깁니다.")
                }.disabled(!isOn)
            }
            .disabled(!Helper.isInstalled)
            Section {
                TextField(text: $id, prompt: Text("숫자 ID")) {
                    Text("디스코드 애플리케이션 ID")
                    Text("디스코드 개발자 페이지에서 만든 자기 애플리케이션의 번호입니다.")
                }
            } footer: {
                Text(Helper.isInstalled ? "이 창은 닫아도 됩니다. 노래를 들을 때만 작은 도우미가 깨어납니다." : "아직 설치되지 않았습니다. scripts/install.sh를 실행하세요.")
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
item.submenu?.addItem(withTitle: "유튜브 디스코드 종료", action: #selector(NSApplication.terminate), keyEquivalent: "q")
edit.submenu = NSMenu(title: "편집")
edit.submenu?.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste), keyEquivalent: "v")
edit.submenu?.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll), keyEquivalent: "a")
menu.items = [item, edit]
app.mainMenu = menu

let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
window.title = "유튜브 디스코드"
window.styleMask = [.titled, .closable, .miniaturizable]
if let at = CommandLine.arguments.firstIndex(of: "--picture"), CommandLine.arguments.count > at + 1, let view = window.contentView {
    // 개발용. 화면에 띄우지 않고 창의 그림만 남긴다.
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
