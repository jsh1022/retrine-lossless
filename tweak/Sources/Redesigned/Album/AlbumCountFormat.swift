import Foundation

@objc(SGRAlbumCountFormat)
final class SGRAlbumCountFormat: NSObject {
    @objc(formatCount:)
    static func formatCount(_ count: UInt64) -> String {
<<<<<<< HEAD
        let showsFraction = count < 100_000 || (100_000_000...1_000_000_000).contains(count)
        let precision = showsFraction ? 1 : 0
        return count.formatted(.number.notation(.compactName)
            .precision(.fractionLength(0...precision))
=======
        let fractional = count < 100_000 || (100_000_000...1_000_000_000).contains(count)
        return count.formatted(.number.notation(.compactName)
            .precision(.fractionLength(0...(fractional ? 1 : 0)))
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
            .rounded(rule: .toNearestOrAwayFromZero))
    }
}
