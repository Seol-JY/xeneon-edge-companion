import EdgeCore

/// The groups widgets are listed in when adding one, in this order. A family without available
/// widgets isn't shown.
enum WidgetFamily: String, CaseIterable, Identifiable {
  case monitors, time, photos, music, web, social, home, developer, controls, layout
  var id: String { rawValue }

  /// The widgets of this family that can be added, in the order of `WidgetKind`.
  var kinds: [WidgetKind] { Self.members[self] ?? [] }

  private static let members = Dictionary(grouping: WidgetKind.allCases.filter(\.isAvailable), by: \.family)

  var title: String {
    switch self {
    case .monitors: return tr("모니터", "Monitors")
    case .time: return tr("시간·날짜", "Time & date")
    case .photos: return tr("사진·영상", "Photos & video")
    case .music: return tr("음악·소리", "Music & sound")
    case .web: return tr("웹페이지", "Web pages")
    case .social: return tr("소셜", "Social")
    case .home: return tr("집", "Home")
    case .developer: return tr("개발", "Developer")
    case .controls: return tr("Mac 제어", "Mac controls")
    case .layout: return tr("배치", "Layout")
    }
  }

  var symbol: String {
    switch self {
    case .monitors: return "gauge.with.dots.needle.50percent"
    case .time: return "clock"
    case .photos: return "photo.on.rectangle.angled"
    case .music: return "music.note"
    case .web: return "globe"
    case .social: return "bubble.left.and.bubble.right"
    case .home: return "house"
    case .developer: return "chevron.left.forwardslash.chevron.right"
    case .controls: return "switch.2"
    case .layout: return "square.dashed"
    }
  }
}

extension WidgetKind {
  /// Where the widget is listed. Without a default, so a new widget has to pick its family.
  var family: WidgetFamily {
    switch self {
    case .cpu: return .monitors
    case .gpu: return .monitors
    case .memory: return .monitors
    case .network: return .monitors
    case .sensors: return .monitors
    case .battery: return .monitors
    case .system: return .monitors
    case .clock: return .time
    case .timer: return .time
    case .media: return .photos
    case .volume: return .music
    case .web: return .web
    case .discord: return .social
    case .homeTemperature: return .home
    case .terminal: return .developer
    case .aiUsage: return .developer
    case .launcher: return .controls
    case .sleep: return .controls
    case .spacer: return .layout
    }
  }

  /// One line on what the widget shows, for the list. Its words can be searched for.
  var summary: String {
    switch self {
    case .cpu: return tr("전체와 코어별 CPU 사용률", "CPU load, overall and per core")
    case .gpu: return tr("GPU 사용률과 그래프", "GPU load with a graph")
    case .memory: return tr("앱, 고정, 압축 메모리 사용량", "Memory in use: apps, wired and compressed")
    case .network: return tr("네트워크와 디스크의 속도", "Network and disk activity")
    case .sensors: return tr("CPU·GPU 온도와 팬 속도", "CPU and GPU temperatures, fan speed")
    case .battery: return tr("전원과 블루투스 기기 배터리", "Power, and Bluetooth device batteries")
    case .system: return tr("칩, macOS, 가동 시간, CPU를 많이 쓰는 앱", "Chip, macOS, uptime and the busiest apps")
    case .clock: return tr("시각과 날짜, 재생 중이면 Apple Music", "Time and date, and Apple Music while it plays")
    case .timer: return tr("1분씩 조절하는 카운트다운", "A countdown you adjust by the minute")
    case .media: return tr("반복 재생하는 사진, GIF, 영상", "A photo, GIF or video on a loop")
    case .volume: return tr("볼륨과 출력 장치", "Volume and output device")
    case .web: return tr("원하는 주소의 웹페이지", "Any address you set")
    case .discord: return tr("음성 통화 상태와 참여자", "Voice calls and who is in them")
    case .homeTemperature: return tr("단축어로 읽는 실내 온도", "Indoor temperature from a shortcut")
    case .terminal: return tr("전체 높이의 터미널", "A full-height terminal")
    case .aiUsage: return tr("Claude Code, Codex 사용 한도", "Claude Code and Codex usage limits")
    case .launcher: return tr("앱, 웹사이트, 명령 실행", "Opens apps, websites and commands")
    case .sleep: return tr("Mac을 깨어 있게 하거나 잠재우기", "Keeps the Mac awake or puts it to sleep")
    case .spacer: return tr("위젯 사이의 빈 칸", "A gap between widgets")
    }
  }

  /// The raw values let a widget be found by its English name in any language.
  func matches(_ query: String) -> Bool {
    WidgetSearch.matches(query, in: [title, summary, family.title, rawValue, family.rawValue])
  }
}
