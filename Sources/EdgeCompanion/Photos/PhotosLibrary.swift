import Foundation
import Photos

/// Read access to the Mac's system photo library through PhotoKit. With iCloud Photos on, that
/// includes photos whose originals are only in iCloud.
enum PhotosLibrary {
  static var isAuthorized: Bool { allows(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

  /// Asks for access if it was never decided. PhotoKit has no read-only level; nothing is written.
  static func requestAccess(_ done: @escaping @MainActor (Bool) -> Void) {
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
      DispatchQueue.main.async { done(allows(status)) }
    }
  }

  private static func allows(_ status: PHAuthorizationStatus) -> Bool {
    status == .authorized || status == .limited
  }

  // MARK: Photos of an album or folder

  /// Photos of one album, or of every album in a folder, one after another. PhotoKit loads the
  /// assets lazily, so this stays small for large albums.
  struct PhotoSet: @unchecked Sendable {
    private let results: [PHFetchResult<PHAsset>]
    let count: Int

    fileprivate init(_ results: [PHFetchResult<PHAsset>]) {
      self.results = results
      count = results.reduce(0) { $0 + $1.count }
    }

    subscript(index: Int) -> PHAsset? {
      var rest = index
      for result in results {
        if rest < result.count { return result.object(at: rest) }
        rest -= result.count
      }
      return nil
    }
  }

  /// nil when the album or folder no longer exists. Slow on large libraries; call off the main thread.
  static func photos(in collectionID: String) -> PhotoSet? {
    if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [collectionID], options: nil).firstObject {
      return PhotoSet([photos(of: album)])
    }
    if let folder = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [collectionID], options: nil).firstObject {
      return PhotoSet(albums(in: folder).map { photos(of: $0) })
    }
    return nil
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
