import UIKit

private enum PrivateFixtureSection: Hashable { case tracks }

@MainActor private final class FixtureSource: UITableViewDiffableDataSource<PrivateFixtureSection, String> {
    @objc var nativeMoves = 0
    @objc var permissions = 0
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        permissions += 1
        return true
    }
    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        nativeMoves += 1
    }
}

@objc(SGDJFixture) @MainActor public final class DJFixture: NSObject {
    @objc public static func source(for table: UITableView) -> NSObject {
        FixtureSource(tableView: table) { _, _, _ in UITableViewCell() }
    }
    @objc public static func show(_ ids: [String], on source: NSObject) {
        var model = NSDiffableDataSourceSnapshot<PrivateFixtureSection, String>()
        model.appendSections([.tracks])
        model.appendItems(ids)
        (source as! FixtureSource).applySnapshotUsingReloadData(model)
    }
}
