import Foundation

/// A value that several threads may use.
final class Kept<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: T
    init(_ value: T) { kept = value }
    var value: T { get { lock.withLock { kept } } set { lock.withLock { kept = newValue } } }
    @discardableResult func change<R>(_ edit: (inout T) -> R) -> R { lock.withLock { edit(&kept) } }
}
