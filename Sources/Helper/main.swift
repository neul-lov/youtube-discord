import Core
import Darwin
import Foundation

// 유튜브 노래를 디스코드에 알리는 도우미. 화면에는 아무것도 띄우지 않고, 스스로 살피는 일도 없다.
// launchd가 127.0.0.1:41755을 지키다가 브라우저의 스크립트가 재생이나 정지를 알리면 켠다. 노래가 멈추고 20초 동안 조용하면 끝난다.
//   YouTubeDiscordHelper <설정 이름> [디스코드 소켓 폴더]
let arguments = CommandLine.arguments
var sockets = UnsafeMutablePointer<Int32>.allocate(capacity: 1), count = 0 // launchd가 새 것으로 바꿔 넣는다.
// 도우미는 앱 안에 있어서 앱의 설정이 곧 자기 설정이고, 자기 이름으로는 suiteName을 쓸 수 없다(nil이 된다).
guard arguments.count > 1, let settings = arguments[1] == Bundle.main.bundleIdentifier ? .standard : UserDefaults(suiteName: arguments[1]),
      launch_activate_socket("Listener", &sockets, &count) == 0, count > 0 else {
    print("launchd가 켜는 프로그램입니다.")
    exit(1)
}
MusicPresence(folder: arguments.count > 2 ? arguments[2] : NSTemporaryDirectory()) { MusicPresence.Source(settings: settings) }.run(on: sockets[0])
