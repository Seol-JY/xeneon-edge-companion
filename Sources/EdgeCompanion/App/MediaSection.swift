import SwiftUI

/// A photo and video widget's settings: its file and how it is shown.
struct MediaSection: View {
  let slotID: UUID
  @ObservedObject var store: SettingsStore

  var body: some View {
    let key = slotID.uuidString
    let item = store.settings.mediaItems[key]
    Section(tr("사진·영상 위젯", "Photo & video widget")) {
      HStack(spacing: 10) {
        Image(systemName: "photo").foregroundStyle(.secondary)
        Text(item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button(tr("파일 선택…", "Choose file…")) { MediaLibrary.choose(for: slotID) }.fixedSize()
      }
      if item != nil {
        Picker(tr("맞춤", "Fit"), selection: Binding(
          get: { store.settings.mediaItems[key]?.fill ?? true },
          set: { store.settings.mediaItems[key]?.fill = $0 })) {
          Text(tr("채우기", "Fill")).tag(true)
          Text(tr("맞추기", "Fit")).tag(false)
        }
        .pickerStyle(.segmented)
      }
    }
  }
}
