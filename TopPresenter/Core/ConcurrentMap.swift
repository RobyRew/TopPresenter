//
//  ConcurrentMap.swift
//  TopPresenter
//
//  Many small files, read on all cores.
//

import Foundation

nonisolated extension Array where Element: Sendable {
    /// In the order of the elements. For work without `await` on a task of its
    /// own, never on the main thread. When that task is cancelled, what was not
    /// begun is left out.
    func concurrentMap<T: Sendable>(_ transform: @Sendable (Element) -> T) -> [T] {
        var all: [T] = []
        all.reserveCapacity(count)
        let width = 256
        for start in stride(from: 0, to: count, by: width) {
            if Task.isCancelled { break }
            let part = Array(self[start ..< Swift.min(start + width, count)])
            all += [T](unsafeUninitializedCapacity: part.count) { buffer, filled in
                nonisolated(unsafe) let places = buffer
                DispatchQueue.concurrentPerform(iterations: part.count) { index in
                    autoreleasepool { (places.baseAddress! + index).initialize(to: transform(part[index])) }
                }
                filled = part.count
            }
        }
        return all
    }
}
