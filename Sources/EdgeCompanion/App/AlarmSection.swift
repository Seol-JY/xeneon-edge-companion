import EdgeCore
import SwiftUI

/// The settings of one monitor: what it shows where there is a choice, then its alarms and limits.
struct MonitorSection: View {
  let kind: WidgetKind
  @Binding var options: WidgetOptions

  var body: some View {
    if kind == .networkQuality {
      Section(kind.title) {
        Picker(tr("핑 대상", "Ping"), selection: $options.pingTarget) {
          ForEach(PingTarget.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        Caption(PingTarget.note)
      }
    }
    if kind == .activity {
      Section(kind.title) {
        Picker(tr("정렬", "Sort by"), selection: $options.activitySort) {
          ForEach(ActivitySort.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
      }
    }
    Section(tr("경보", "Alarms")) {
      Toggle(tr("한도를 넘으면 경보", "Alarm when a limit is crossed"), isOn: $options.alarms.isOn)
      if options.alarms.isOn {
        Picker(tr("넘은 채로 있어야 하는 시간", "Past the limit for"), selection: $options.alarms.delay) {
          ForEach(AlarmSettings.delays, id: \.self) { Text(AlarmSettings.title(ofDelay: $0)).tag($0) }
        }
        Toggle(tr("소리", "Sound"), isOn: $options.alarms.sound)
        Toggle(tr("다른 페이지를 볼 때 배너로 알림", "Banner while another page is showing"), isOn: $options.alarms.banner)
        Caption(AlarmSettings.note)
      }
    }
    if options.alarms.isOn {
      Section(tr("한도", "Limits")) {
        ForEach(kind.alarmMetrics, id: \.self) { LimitRows(metric: $0, limit: $options.alarms[$0]) }
        Button(tr("기본 한도로 되돌리기", "Reset to the default limits")) { options.alarms.resetLimits() }
          .disabled(!options.alarms.hasOwnLimits)
      }
    }
  }
}

private struct Caption: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

private struct LimitRows: View {
  let metric: AlarmMetric
  @Binding var limit: AlarmLimit

  var body: some View {
    Toggle(metric.title, isOn: $limit.isOn)
    if limit.isOn {
      HStack(spacing: 18) {
        Spacer()
        stepper(.warning, limit.warning)
        stepper(.critical, limit.critical)
      }
    }
  }

  private func stepper(_ level: AlarmLevel, _ value: Double) -> some View {
    // The label is laid out here: a form stretches a stepper's own label over the whole row.
    HStack(spacing: 5) {
      Image(systemName: level.symbol).foregroundStyle(level == .critical ? Color.red : Color.orange)
      Text(level.title).foregroundStyle(.secondary)
      Text(metric.formatLimit(value)).monospacedDigit().frame(minWidth: 86, alignment: .trailing)
      Stepper {
        Text("\(metric.title), \(level.title)")
      } onIncrement: {
        step(level, 1)
      } onDecrement: {
        step(level, -1)
      }
      .labelsHidden()
    }
    .lineLimit(1)
  }

  private func step(_ level: AlarmLevel, _ steps: Int) {
    if let next = limit.moving(level, by: steps, rule: metric.rule) { limit = next }
  }
}

// MARK: - Text

extension AlarmSettings {
  static func title(ofDelay seconds: Double) -> String {
    switch seconds {
    case 0: return tr("바로", "At once")
    case ..<60: return tr("\(Int(seconds))초", "\(Int(seconds)) s")
    default: return tr("\(Int(seconds / 60))분", "\(Int(seconds / 60)) min")
    }
  }

  static var note: String {
    tr("한도를 넘으면 위젯 전체가 주황(주의)이나 빨강(위험)으로 깜빡여요. 위젯을 누르면 깜빡임과 소리가 멈춰요. 대시보드가 보이는 동안에만 확인해요.",
       "Past a limit the whole widget flashes amber (warning) or red (critical). Tap the widget to stop the flashing and the sound. Limits are checked while the dashboard is showing.")
  }
}

extension AlarmMetric {
  /// A limit in words that say which side of it is bad.
  func formatLimit(_ value: Double) -> String { (rule.isBelow ? "≤ " : "≥ ") + format(value) }
}

extension PingTarget {
  static var note: String {
    tr("공유기: macOS가 로컬 네트워크 접근을 물어봐요. 인터넷: 2초마다 작은 패킷을 Cloudflare(1.1.1.1)로 보내요.",
       "Router: macOS asks for access to the local network. Internet: sends a small packet to Cloudflare (1.1.1.1) every 2 seconds.")
  }
}
