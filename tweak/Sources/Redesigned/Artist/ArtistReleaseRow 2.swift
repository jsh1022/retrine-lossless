// The album a row of an artist's release lists is, from the props Element_List's cell renders: the 9.2.2 and 9.2.4
// binaries' reflection metadata name, for the artist page's list, CreatorPages_CreatorPageImpl.LCR_Structure with
// .albumRelease / .albumDownloadedRelease, each an item whose albumUri is a URL; for its Show all page,
// CreatorPages_ReleasesPageImpl.ReleasesPageItem with .releaseRow / .releaseRowWithAlbumV4, each an item whose uri is
// a URL. The cell's contentView itself is an Element_UIKit.ElementContentView holding them as elementConfiguration.props.
// Any other model, case or shape -- 9.1.90 has none of these types -- is no release. Main thread only.
import UIKit

@objc(SGRArtistReleaseRow)
final class SGRArtistReleaseRow: NSObject {
    private static let releaseFields = [
        "CreatorPages_CreatorPageImpl.LCR_Structure": ["albumRelease": "albumUri", "albumDownloadedRelease": "albumUri"],
        "CreatorPages_ReleasesPageImpl.ReleasesPageItem": ["releaseRow": "uri", "releaseRowWithAlbumV4": "uri"],
    ]

    @objc(albumURIOf:)
    static func albumURI(of content: UIView) -> String? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration"),
              let props = SGStoredField.child(configuration, "props"),
              let fields = releaseFields[String(reflecting: type(of: props))] else { return nil }
        let structure = Mirror(reflecting: props)
        guard structure.displayStyle == .enum, let item = structure.children.first, let label = item.label,
              let field = fields[label], let url = SGStoredField.child(item.value, field) as? URL else { return nil }
        return url.absoluteString
    }
}
