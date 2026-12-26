import Foundation
import Photos

/// The Mac's system photo library through PhotoKit. With iCloud Photos on, that includes photos
/// whose originals are only in iCloud. Nothing is changed except by the actions on a photo shown in
/// a widget (favorite, remove from album, hide).
enum PhotosLibrary {
  static var isAuthorized: Bool { allows(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

  /// Asks for access if it was never decided. PhotoKit has no read-only level.
  static func requestAccess(_ done: @escaping @MainActor (Bool) -> Void) {
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
      DispatchQueue.main.async { done(allows(status)) }
    }
  }

  private static func allows(_ status: PHAuthorizationStatus) -> Bool {
    status == .authorized || status == .limited
  }

  // MARK: Photos of an album or folder

  /// A photo with the album it was drawn from: the widget's album, or for a folder the album in it.
  struct Photo {
    let asset: PHAsset
    let album: PHAssetCollection

    var ref: Ref { Ref(asset: asset.localIdentifier, album: album.localIdentifier) }

    /// A photo by its identifiers, to come back to it later.
    struct Ref: Equatable, Sendable {
      let asset: String
      let album: String
    }
  }

  /// Photos of one album, or of every album in a folder, one after another. PhotoKit loads the
  /// assets lazily, so this stays small for large albums.
  struct PhotoSet: @unchecked Sendable {
    private let parts: [(album: PHAssetCollection, photos: PHFetchResult<PHAsset>)]
    let count: Int

    fileprivate init(_ albums: [PHAssetCollection]) {
      parts = albums.map { ($0, PhotosLibrary.photos(of: $0)) }
      count = parts.reduce(0) { $0 + $1.photos.count }
    }

    subscript(index: Int) -> Photo? {
      var rest = index
      for part in parts {
        if rest < part.photos.count { return Photo(asset: part.photos.object(at: rest), album: part.album) }
        rest -= part.photos.count
      }
      return nil
    }

    func index(of photo: Photo) -> Int? {
      var offset = 0
      for part in parts {
        if part.album.localIdentifier == photo.album.localIdentifier {
          let index = part.photos.index(of: photo.asset)
          return index == NSNotFound ? nil : offset + index
        }
        offset += part.photos.count
      }
      return nil
    }
  }

  /// nil when the album or folder no longer exists. Slow on large libraries; call off the main thread.
  static func photos(in collectionID: String) -> PhotoSet? {
    if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [collectionID], options: nil).firstObject {
      return PhotoSet([album])
    }
    if let folder = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [collectionID], options: nil).firstObject {
      return PhotoSet(albums(in: folder))
    }
    return nil
  }

  /// nil when the photo or its album is gone, or the photo was hidden.
  static func photo(_ ref: Photo.Ref) -> Photo? {
    guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [ref.album], options: nil).firstObject,
          let asset = PHAsset.fetchAssets(withLocalIdentifiers: [ref.asset], options: nil).firstObject,
          !asset.isHidden,
          PHAsset.fetchAssets(in: album, options: nil).index(of: asset) != NSNotFound
    else { return nil }
    return Photo(asset: asset, album: album)
  }

  // MARK: Changing a photo

  /// Favorite and Hide: not for photos of shared albums, which belong to whoever shared them.
  static func canEdit(_ photo: Photo) -> Bool { photo.asset.canPerform(.properties) }

  /// Only albums made in Photos; smart albums and shared albums can't be changed this way.
  static func canRemove(_ photo: Photo) -> Bool { photo.album.canPerform(.removeContent) }

  static func setFavorite(_ favorite: Bool, _ photo: Photo, done: @escaping @MainActor (Error?) -> Void) {
    let asset = photo.asset
    change({ PHAssetChangeRequest(for: asset).isFavorite = favorite }, done: done)
  }

  /// Takes the photo out of its album only; it stays in the library and any other album.
  static func remove(_ photo: Photo, done: @escaping @MainActor (Error?) -> Void) {
    let asset = photo.asset, album = photo.album
    change({ PHAssetCollectionChangeRequest(for: album)?.removeAssets([asset] as NSArray) }, done: done)
  }

  /// Moves the photo to the Hidden album, which takes it out of every other album and view.
  static func hide(_ photo: Photo, done: @escaping @MainActor (Error?) -> Void) {
    let asset = photo.asset
    change({ PHAssetChangeRequest(for: asset).isHidden = true }, done: done)
  }

  private static func change(_ request: @escaping () -> Void, done: @escaping @MainActor (Error?) -> Void) {
    PHPhotoLibrary.shared().performChanges(request) { ok, error in
      if let error { Log.error(.dashboard, "photos change failed: \(error.localizedDescription)") }
      DispatchQueue.main.async { done(ok ? nil : error ?? CocoaError(.featureUnsupported)) }
    }
  }

  /// No sort order is given, so the album keeps its own.
  private static func photos(of album: PHAssetCollection) -> PHFetchResult<PHAsset> {
    let options = PHFetchOptions()
    options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
    options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
    return PHAsset.fetchAssets(in: album, options: options)
  }

  private static func albums(in folder: PHCollectionList) -> [PHAssetCollection] {
    list(PHCollection.fetchCollections(in: folder, options: nil)).flatMap { child -> [PHAssetCollection] in
      if let album = child as? PHAssetCollection { return [album] }
      if let folder = child as? PHCollectionList { return albums(in: folder) }
      return []
    }
  }

  // MARK: Choosing

  /// An album, or a folder with the albums in it.
  struct Node: Identifiable, Sendable {
    let id: String
    let title: String
    let symbol: String
    let count: Int
    var children: [Node]?
  }

  struct Catalog: Sendable {
    var library: [Node] = []
    var albums: [Node] = []
    var shared: [Node] = []

    var isEmpty: Bool { library.isEmpty && albums.isEmpty && shared.isEmpty }

    func node(_ id: String) -> Node? {
      func find(_ nodes: [Node]) -> Node? {
        for node in nodes {
          if node.id == id { return node }
          if let found = find(node.children ?? []) { return found }
        }
        return nil
      }
      return find(library + albums + shared)
    }
  }

  /// Everything that can be picked. Counts every album; call off the main thread.
  static func catalog() -> Catalog {
    // Named one by one, which leaves out Hidden and Recently Deleted.
    let smart: [(PHAssetCollectionSubtype, String)] = [
      (.smartAlbumUserLibrary, "photo.on.rectangle"),
      (.smartAlbumFavorites, "heart"),
      (.smartAlbumRecentlyAdded, "clock"),
      (.smartAlbumSelfPortraits, "person.crop.square"),
      (.smartAlbumDepthEffect, "camera.aperture"),
      (.smartAlbumLivePhotos, "livephoto"),
      (.smartAlbumPanoramas, "pano"),
      (.smartAlbumScreenshots, "camera.viewfinder"),
    ]
    let library = smart.flatMap { subtype, symbol in
      list(PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)).map { node($0, symbol: symbol) }
    }
    let shared = list(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil))
      .map { node($0, symbol: "person.2.crop.square.stack") }
    return Catalog(library: library.filter { $0.count > 0 },
                   albums: nodes(PHCollectionList.fetchTopLevelUserCollections(with: nil)),
                   shared: shared)
  }

  private static func nodes(_ collections: PHFetchResult<PHCollection>) -> [Node] {
    list(collections).compactMap { collection in
      if let album = collection as? PHAssetCollection { return node(album, symbol: "rectangle.stack") }
      guard let folder = collection as? PHCollectionList else { return nil }
      let children = nodes(PHCollection.fetchCollections(in: folder, options: nil))
      return Node(id: folder.localIdentifier, title: folder.localizedTitle ?? tr("폴더", "Folder"), symbol: "folder",
                  count: children.reduce(0) { $0 + $1.count }, children: children)
    }
  }

  private static func node(_ album: PHAssetCollection, symbol: String) -> Node {
    Node(id: album.localIdentifier, title: album.localizedTitle ?? tr("앨범", "Album"), symbol: symbol, count: photos(of: album).count)
  }

  private static func list<T: AnyObject>(_ result: PHFetchResult<T>) -> [T] {
    result.objects(at: IndexSet(integersIn: 0 ..< result.count))
  }
}
