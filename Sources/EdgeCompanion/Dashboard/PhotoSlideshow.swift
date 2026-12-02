import AppKit
import EdgeCore
import Photos
import SwiftUI

/// Steps through the photos of one media widget's album. It runs only while the widget is on
/// screen, and is kept per widget so that turning dashboard pages comes back to the same photo.
@MainActor final class PhotoSlideshow: ObservableObject {
  enum Status { case loading, noAccess, missing, empty, unavailable }

  struct Frame {
    let id: Int
    let image: NSImage
  }

  /// The photo on screen; `status` says why while there is none.
  @Published private(set) var frame: Frame?
  @Published private(set) var status = Status.loading

  private static var all: [UUID: PhotoSlideshow] = [:]

  static func of(_ slotID: UUID) -> PhotoSlideshow {
    if let existing = all[slotID] { return existing }
    let new = PhotoSlideshow()
    all[slotID] = new
    return new
  }

  /// Forgets the slideshows of widgets that no longer show an album.
  static func prune(keeping slots: Set<String>) {
    all = all.filter { slots.contains($0.key.uuidString) }
  }

  /// How long a photo may take to arrive from iCloud before the preview on this Mac is used.
  private static let downloadTimeout: TimeInterval = 20
  /// The album is read again this often, to pick up added and removed photos.
  private static let refetchInterval: TimeInterval = 300

  private var album: PhotoAlbumItem?
  private var targetSize = CGSize.zero
  private var viewers = 0
  private var photos: PhotosLibrary.PhotoSet?
  private var fetchedAt = Date.distantPast
  private var order = SlideshowOrder()
  private var timer: Timer?
  private var isLoading = false
  /// Bumped to make callbacks of an abandoned load do nothing.
  private var generation = 0
  private var request: PHImageRequestID?
  private var observer: NSObjectProtocol?

  private var isRunning: Bool { viewers > 0 && !TelemetryHub.shared.isSuspended }

  private init() {
    observer = NotificationCenter.default.addObserver(forName: .edgeDashboardSuspensionChanged, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.update() }
    }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  func retain() {
    viewers += 1
    update()
  }

  func release() {
    viewers = max(0, viewers - 1)
    update()
  }

  /// `size` is in pixels.
  func configure(_ new: PhotoAlbumItem, size: CGSize) {
    targetSize = size
    let old = album
    album = new
    if old?.collectionID != new.collectionID {
      abandonLoad()
      stopTimer()
      photos = nil
      order = SlideshowOrder()
      frame = nil
      status = .loading
    } else if old?.interval != new.interval {
      stopTimer()
    }
    update()
  }

  /// Shows the next photo now.
  func advance() {
    guard let album, isRunning, !isLoading else { return }
    stopTimer()
    isLoading = true
    generation += 1
    let current = generation
    guard PhotosLibrary.isAuthorized else {
      PhotosLibrary.requestAccess { [weak self] granted in
        guard let self, self.generation == current else { return }
        self.isLoading = false
        if granted { self.advance() } else { self.fail(.noAccess) }
      }
      return
    }
    if let photos, photos.count > 0, Date().timeIntervalSince(fetchedAt) < Self.refetchInterval {
      showNext(of: photos, attempts: 3)
      return
    }
    let id = album.collectionID
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let fetched = PhotosLibrary.photos(in: id)
      DispatchQueue.main.async {
        guard let self, self.generation == current else { return }
        self.photos = fetched
        self.fetchedAt = Date()
        if let fetched { self.showNext(of: fetched, attempts: 3) } else { self.fail(.missing) }
      }
    }
  }

  // MARK: Loading

  private func update() {
    guard isRunning, album != nil else {
      stopTimer()
      return
    }
    guard !isLoading, timer == nil else { return }
    if frame == nil { advance() } else { schedule() }
  }

  private func schedule() {
    stopTimer()
    guard isRunning, let album else { return }
    let t = Timer(timeInterval: max(album.interval, 3), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.advance() }
    }
    t.tolerance = 0.5
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func stopTimer() {
    timer?.invalidate()
    timer = nil
  }

  /// Loads the next photo; one that can't be loaded is passed over, up to `attempts` in a row.
  private func showNext(of photos: PhotosLibrary.PhotoSet, attempts: Int) {
    guard let index = order.next(count: photos.count, shuffle: album?.shuffle ?? false), let asset = photos[index] else {
      fail(.empty)
      return
    }
    generation += 1
    let current = generation
    let options = PHImageRequestOptions()
    // A preview arrives first when there is one, as a fallback for originals that can't be downloaded.
    options.deliveryMode = .opportunistic
    options.resizeMode = .fast
    options.isNetworkAccessAllowed = true
    var preview: NSImage?

    let finish: @MainActor (NSImage?) -> Void = { [weak self] image in
      guard let self, self.generation == current else { return }
      self.generation += 1
      self.request = nil
      if let image {
        self.show(image)
      } else if attempts > 1 {
        self.showNext(of: photos, attempts: attempts - 1)
      } else {
        self.fail(.unavailable)
      }
    }

    // Aspect-fill size covers both ways of fitting, so switching between them needs no reload.
    request = PHImageManager.default().requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, info in
      let isPreview = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
      // Always through the queue: a cached photo may be delivered before `request` is assigned.
      DispatchQueue.main.async {
        if isPreview { preview = image ?? preview } else { finish(image ?? preview) }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.downloadTimeout) { [weak self] in
      guard let self, self.generation == current else { return }
      if let request = self.request { PHImageManager.default().cancelImageRequest(request) }
      finish(preview)
    }
  }

  private func show(_ image: NSImage) {
    isLoading = false
    withAnimation(.easeInOut(duration: 0.8)) { frame = Frame(id: generation, image: image) }
    schedule()
  }

  /// Keeps a photo already on screen if loading merely failed, and tries again later.
  private func fail(_ reason: Status) {
    isLoading = false
    status = reason
    if reason != .unavailable { frame = nil }
    schedule()
  }

  private func abandonLoad() {
    generation += 1
    if let request { PHImageManager.default().cancelImageRequest(request) }
    request = nil
    isLoading = false
  }
}

/// A Photos album as a slideshow filling the card. Tap for the next photo.
struct PhotoSlideshowView: View {
  let album: PhotoAlbumItem
  @ObservedObject var slideshow: PhotoSlideshow
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    GeometryReader { geo in
      ZStack {
        Theme.card
        if let frame = slideshow.frame {
          Image(nsImage: frame.image)
            .resizable()
            .aspectRatio(contentMode: album.fill ? .fill : .fit)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .id(frame.id)
            .transition(.opacity)
        } else {
          placeholder
        }
      }
      .onAppear {
        slideshow.configure(album, size: pixels(geo.size))
        slideshow.retain()
      }
      .onDisappear { slideshow.release() }
      .onChange(of: album) { _, new in slideshow.configure(new, size: pixels(geo.size)) }
      .onChange(of: geo.size) { _, size in slideshow.configure(album, size: pixels(size)) }
    }
    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        .strokeBorder(Theme.cardBorder, lineWidth: 1)
    )
    .contentShape(Rectangle())
    .onTapGesture { slideshow.advance() }
  }

  private func pixels(_ size: CGSize) -> CGSize {
    CGSize(width: size.width * displayScale, height: size.height * displayScale)
  }

  private var placeholder: some View {
    VStack(alignment: .leading, spacing: 10) {
      Image(systemName: "photo.stack").font(.system(size: 28, weight: .semibold))
      Text(message).font(Theme.text(15, weight: .medium))
    }
    .foregroundStyle(Theme.textSecondary)
    .padding(18)
  }

  private var message: String {
    switch slideshow.status {
    case .loading: return tr("\(album.title) 불러오는 중…", "Loading \(album.title)…")
    case .noAccess: return tr("시스템 설정 > 개인정보 보호 및 보안 > 사진에서 EdgeCompanion을 허용해 주세요", "Allow EdgeCompanion in System Settings > Privacy & Security > Photos")
    case .missing: return tr("\(album.title) 앨범을 찾을 수 없어요. 위젯 배치에서 다시 골라 주세요", "\(album.title) is no longer in Photos. Pick another album in Widget layout")
    case .empty: return tr("\(album.title)에 사진이 없어요", "No photos in \(album.title)")
    case .unavailable: return tr("사진을 불러오지 못했어요. 잠시 후 다시 시도할게요", "Couldn't load the photos; trying again shortly")
    }
  }
}
