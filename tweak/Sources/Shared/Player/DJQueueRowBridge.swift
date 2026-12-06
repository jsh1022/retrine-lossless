import UIKit

@MainActor private protocol RetrineQueueRows {
    func rowID(at path: IndexPath) -> String?
}

extension UITableViewDiffableDataSource: RetrineQueueRows {
    fileprivate func rowID(at path: IndexPath) -> String? {
        itemIdentifier(for: path) as? String
    }
}

@objc(SGDJRowBridge) @MainActor public final class DJQueueRowBridge: NSObject {
    @objc(rowIDInTable:atIndexPath:)
    public static func rowID(in table: UITableView, at path: IndexPath) -> String? {
        (table.dataSource as? RetrineQueueRows)?.rowID(at: path)
    }
}
