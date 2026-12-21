import UIKit

@MainActor private protocol SpotiHoeQueueRows {
    func rowID(at path: IndexPath) -> String?
}

extension UITableViewDiffableDataSource: SpotiHoeQueueRows {
    fileprivate func rowID(at path: IndexPath) -> String? {
        itemIdentifier(for: path) as? String
    }
}

@objc(SGDJRowBridge) @MainActor public final class DJQueueRowBridge: NSObject {
    @objc(diffableBaseClassForDataSource:)
    public static func diffableBaseClass(for dataSource: AnyObject) -> AnyClass? {
        var current: AnyClass? = object_getClass(dataSource)
        var base: AnyClass?
        while let cls = current, cls is SpotiHoeQueueRows.Type {
            base = cls
            current = class_getSuperclass(cls)
        }
        return base
    }

    @objc(rowIDInTable:atIndexPath:)
    public static func rowID(in table: UITableView, at path: IndexPath) -> String? {
        (table.dataSource as? SpotiHoeQueueRows)?.rowID(at: path)
    }
}
