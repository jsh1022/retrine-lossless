// The artist page's release rows as 9.2.2 and 9.2.4 model them (Redesigned/Artist/ArtistReleaseRow.swift), built as
// module CreatorPages_CreatorPageImpl so the types carry Spotify's names: the cell's contentView is the
// Element_UIKit.ElementContentView-shaped view its content configuration makes, whose elementConfiguration.props is an
// LCR_Structure, with an ElementView inside. LegacyStructure has the same case under another type.
import UIKit

public struct InstrumentationData { let page: String }

public enum LCR_Structure {
    public struct AlbumReleaseItem { let id: String; let instrumentationData: InstrumentationData; let albumUri: URL; let showsReleaseDate: Bool }
    public struct AlbumDownloadedReleaseItem { let id: String; let instrumentationData: InstrumentationData; let albumUri: URL }
    public struct PopularTrackItem { let id: String; let uri: URL }
    case albumRelease(AlbumReleaseItem)
    case albumDownloadedRelease(AlbumDownloadedReleaseItem)
    case popularTrack(PopularTrackItem)
}

public enum LegacyStructure {
    public struct AlbumReleaseItem { let albumUri: URL }
    case albumRelease(AlbumReleaseItem)
}

struct ElementContentConfiguration<Props>: UIContentConfiguration {
    let id: String
    let props: Props
    func makeContentView() -> UIView & UIContentView { ElementContentView(self) }
    func updated(for state: UIConfigurationState) -> Self { self }
}

// The cell's contentView once the configuration is set, kept across reuse with each row's props, its ElementView inside.
final class ElementContentView<Props>: UIView, UIContentView {
    var elementConfiguration: ElementContentConfiguration<Props>
    var configuration: UIContentConfiguration {
        get { elementConfiguration }
        set { elementConfiguration = newValue as! ElementContentConfiguration<Props> }
    }
    init(_ configuration: ElementContentConfiguration<Props>) {
        elementConfiguration = configuration
        super.init(frame: .zero)
        let element = ElementView(frame: bounds)
        element.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(element)
    }
    func supports(_ configuration: UIContentConfiguration) -> Bool { configuration is ElementContentConfiguration<Props> }
    required init?(coder: NSCoder) { nil }
}

final class ElementView: UIView {}

func configure<Props>(_ cell: UICollectionViewCell, _ props: Props) -> UIView {
    cell.contentConfiguration = ElementContentConfiguration(id: UUID().uuidString, props: props)
    return cell.contentView
}

@objc(SGRCreatorReleaseFixture)
public final class SGRCreatorReleaseFixture: NSObject {
    private static let data = InstrumentationData(page: "creator-page")

    @objc(releaseRow:downloaded:in:)
    public static func releaseRow(_ album: String, downloaded: Bool, in cell: UICollectionViewCell) -> UIView {
        let uri = URL(string: album)!
        return configure(cell, downloaded ? LCR_Structure.albumDownloadedRelease(.init(id: album, instrumentationData: data, albumUri: uri))
                                          : LCR_Structure.albumRelease(.init(id: album, instrumentationData: data, albumUri: uri, showsReleaseDate: true)))
    }

    @objc(trackRow:in:)
    public static func trackRow(_ track: String, in cell: UICollectionViewCell) -> UIView {
        configure(cell, LCR_Structure.popularTrack(.init(id: track, uri: URL(string: track)!)))
    }

    @objc(legacyReleaseRow:in:)
    public static func legacyReleaseRow(_ album: String, in cell: UICollectionViewCell) -> UIView {
        configure(cell, LegacyStructure.albumRelease(.init(albumUri: URL(string: album)!)))
    }
}
