import UIKit

private protocol SGRPlaylistDiffableIdentifier {
    func identifier(at indexPath: IndexPath) -> Any?
    func countColumnIdentifiers() -> [Any]
}

extension UICollectionViewDiffableDataSource: SGRPlaylistDiffableIdentifier {
    fileprivate func identifier(at indexPath: IndexPath) -> Any? {
        itemIdentifier(for: indexPath)
    }

    fileprivate func countColumnIdentifiers() -> [Any] {
        snapshot().itemIdentifiers
    }
}

// These are the playlist diffable identifiers and stored fields in the Spotify 9.2.2 binary.
// Read the track URL from the typed snapshot. A row ID or track title is not a track URI.
@objc(SGRPlaylistTrackIdentity)
final class SGRPlaylistTrackIdentity: NSObject {
    private static let module = "ListUXPlatform_FreeTierPlaylistImpl."

    private static func field(_ name: String, of value: Any) -> Any? {
        Mirror(reflecting: value).children.first { $0.label == name }?.value
    }

    private static func unwrap(_ value: Any?) -> Any? {
        guard let value else { return nil }
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional ? mirror.children.first?.value : value
    }

    private static func source(in collection: UICollectionView, controller: UIViewController) -> SGRPlaylistDiffableIdentifier? {
        if let source = collection.dataSource as? SGRPlaylistDiffableIdentifier { return source }

        // The playlist coordinator also owns the native generic data source, even when UIKit
        // installs a forwarding object as collection.dataSource.
        let fields = ["cellProviderCoordinator", "dataSource", "diffableDataSource"]
        var value: Any = controller
        for field in fields {
            guard let stored = unwrap(SGStoredField.child(value, field)) else { return nil }
            value = stored
        }
        return value as? SGRPlaylistDiffableIdentifier
    }

    @objc(uriFromCollection:cell:controller:)
    static func uri(from collection: UICollectionView, cell: UICollectionViewCell, controller: UIViewController) -> String? {
        guard let index = collection.indexPath(for: cell),
              let identifier = source(in: collection, controller: controller)?.identifier(at: index) else { return nil }
        return uri(fromIdentifier: identifier)
    }

    @objc(urisFromCollection:controller:)
    static func uris(from collection: UICollectionView, controller: UIViewController) -> [String] {
        source(in: collection, controller: controller)?.countColumnIdentifiers().compactMap {
            uri(fromIdentifier: $0)
        } ?? []
    }

    @objc(uriFromIdentifier:)
    static func uri(fromIdentifier identifier: Any) -> String? {
        // UIKit returns Swift diffable identifiers boxed as Objective-C objects.
        let value = (identifier as? AnyHashable)?.base ?? identifier
        switch String(reflecting: type(of: value)) {
        case module + "SectionItemIdentifier":
            guard let track = field("playlistTrack", of: value) else { return nil }
            return (field("track", of: track) as? URL)?.absoluteString
        case module + "FTPSnapshotItem":
            guard let props = field("item", of: value),
                  let item = field("item", of: props),
                  String(reflecting: type(of: item)) == module + "PLTrackViewModelImplementation",
                  let track = field("track", of: item) else { return nil }
            return (field("uri", of: track) as? URL)?.absoluteString
        default:
            return nil
        }
    }
}
