import Combine
import Foundation

/// An ordered, observable play queue with an explicit cursor.
///
/// Kept separate from the player so that CarPlay, the phone UI and the queue
/// itself all read the same state without the player owning placement logic.
public final class Queue: ObservableObject {
    @Published public private(set) var items: [MediaItem] = []
    @Published public private(set) var currentIndex: Int?
    /// Source label shown in CarPlay ("Search results", a playlist, a channel).
    @Published public private(set) var sourceTitle: String = "Queue"
    @Published public var isRepeatEnabled = false
    @Published public var isShuffleEnabled = false

    public init() {}

    public var current: MediaItem? {
        guard let currentIndex, items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    public var isEmpty: Bool { items.isEmpty }

    public func replace(with items: [MediaItem], startingAt index: Int = 0, sourceTitle: String) {
        self.items = items
        self.sourceTitle = sourceTitle
        self.currentIndex = items.indices.contains(index) ? index : (items.isEmpty ? nil : 0)
    }

    public func append(_ items: [MediaItem]) {
        let existing = Set(self.items.map(\.videoID))
        self.items.append(contentsOf: items.filter { !existing.contains($0.videoID) })
    }

    /// Advances the cursor. Returns `nil` at the end of an un-repeated queue.
    @discardableResult
    public func advance(by delta: Int = 1) -> MediaItem? {
        guard !items.isEmpty else { return nil }
        guard let currentIndex else {
            self.currentIndex = 0
            return items[0]
        }

        if isShuffleEnabled, items.count > 1 {
            var next = currentIndex
            while next == currentIndex { next = Int.random(in: 0..<items.count) }
            self.currentIndex = next
            return items[next]
        }

        var next = currentIndex + delta
        if next >= items.count {
            guard isRepeatEnabled else {
                self.currentIndex = currentIndex
                return nil
            }
            next = 0
        } else if next < 0 {
            guard isRepeatEnabled else {
                self.currentIndex = currentIndex
                return nil
            }
            next = items.count - 1
        }

        self.currentIndex = next
        return items[next]
    }

    /// Pops the next item for automatic continuation; `nil` when playback
    /// should stop. Differs from `advance` only in that it must not silently
    /// wrap when the user turned repeat off.
    public func nextForAutoAdvance() -> MediaItem? {
        guard let currentIndex, !items.isEmpty else { return nil }
        let candidate = currentIndex + 1
        guard candidate < items.count else {
            return isRepeatEnabled ? items.first : nil
        }
        self.currentIndex = candidate
        return items[candidate]
    }

    public func jump(to item: MediaItem) {
        guard let index = items.firstIndex(where: { $0.videoID == item.videoID }) else { return }
        currentIndex = index
    }
}
