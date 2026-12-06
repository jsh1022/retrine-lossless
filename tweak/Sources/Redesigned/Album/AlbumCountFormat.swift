import Foundation

@objc(SGRAlbumCountFormat)
final class SGRAlbumCountFormat: NSObject {
    @objc(formatCount:)
    static func formatCount(_ count: UInt64) -> String {
        let showsFraction = count < 100_000 || (100_000_000...1_000_000_000).contains(count)
        let precision = showsFraction ? 1 : 0
        return count.formatted(.number.notation(.compactName)
            .precision(.fractionLength(0...precision))
            .rounded(rule: .toNearestOrAwayFromZero))
    }
}
