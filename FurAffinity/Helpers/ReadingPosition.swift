//
//  ReadingPosition.swift
//  FurAffinity
//

@MainActor
final class ReadingPosition {
    private static let activeHeight = 0.3

    private var activeIDs: Set<Int> = []

    func record(id: Int, extent: ClosedRange<Double>?) -> Bool {
        guard let extent, extent.contains(Self.activeHeight) else {
            activeIDs.remove(id)
            return false
        }
        activeIDs.insert(id)
        return true
    }

    func recycle(id: Int) -> Int? {
        activeIDs.remove(id)
        return activeIDs.first
    }
}
