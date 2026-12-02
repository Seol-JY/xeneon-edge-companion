import SwiftUI

/// Sheet for picking the Photos album or folder a media widget shows.
struct PhotoAlbumPicker: View {
  let slotID: UUID
  @Environment(\.dismiss) private var dismiss
  @State private var catalog: PhotosLibrary.Catalog?
  @State private var denied = false
  @State private var selection: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("사진 앨범 선택", "Choose a Photos album")).font(.headline)
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      Text(tr("사진 앱의 시스템 사진 보관함을 읽어요. iCloud 사진이 켜져 있으면 iCloud에만 있는 사진도 나와요. 폴더를 고르면 그 안의 모든 앨범을 보여 줘요.",
              "Reads the system photo library of the Photos app, including photos only in iCloud when iCloud Photos is on. A folder shows all the albums in it."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button(tr("취소", "Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("선택", "Choose"), action: choose)
          .keyboardShortcut(.defaultAction)
          .disabled(selectedNode == nil)
      }
    }
    .padding(20)
    .frame(width: 440, height: 520)
    .onAppear(perform: load)
  }

  @ViewBuilder
  private var content: some View {
    if denied {
      VStack(spacing: 10) {
        Text(tr("EdgeCompanion이 사진을 볼 수 없어요. 시스템 설정에서 허용한 뒤 다시 열어 주세요.",
                "EdgeCompanion isn't allowed to see your photos. Allow it in System Settings, then open this again."))
          .multilineTextAlignment(.center)
        Button(tr("시스템 설정 열기", "Open System Settings")) { Permissions.openPhotosSettings() }
      }
    } else if let catalog {
      List(selection: $selection) {
        section(tr("보관함", "Library"), catalog.library)
        section(tr("나의 앨범", "My albums"), catalog.albums)
        section(tr("공유 앨범", "Shared albums"), catalog.shared)
      }
      .overlay {
        if catalog.isEmpty {
          Text(tr("사진 보관함이 비어 있어요", "The photo library is empty")).foregroundStyle(.secondary)
        }
      }
    } else {
      ProgressView()
    }
  }

  @ViewBuilder
  private func section(_ title: String, _ nodes: [PhotosLibrary.Node]) -> some View {
    if !nodes.isEmpty {
      Section(title) {
        OutlineGroup(nodes, children: \.children) { node in
          HStack {
            Label(node.title, systemImage: node.symbol).lineLimit(1)
            Spacer()
            Text("\(node.count)").monospacedDigit().foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private var selectedNode: PhotosLibrary.Node? { selection.flatMap { catalog?.node($0) } }

  private func load() {
    selection = SettingsStore.shared.settings.photoAlbums[slotID.uuidString]?.collectionID
    PhotosLibrary.requestAccess { granted in
      denied = !granted
      guard granted else { return }
      DispatchQueue.global(qos: .userInitiated).async {
        let loaded = PhotosLibrary.catalog()
        DispatchQueue.main.async { catalog = loaded }
      }
    }
  }

  private func choose() {
    guard let node = selectedNode else { return }
    MediaLibrary.assign(albumID: node.id, title: node.title, to: slotID)
    dismiss()
  }
}
