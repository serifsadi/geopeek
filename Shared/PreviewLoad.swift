//
//  PreviewLoad.swift
//  Shared — compiled into the app, the preview, and the thumbnail appex.
//
//  Which in-flight open may update the window. A newer open invalidates
//  every earlier ticket. Cancelled opens do not apply either.
//

/// Tickets for file loads started in one window.
struct FileLoadGate: Sendable {
    private(set) var current: UInt64 = 0
    /// Counts everything the user did in this window, in order.
    private var clock: UInt64 = 0
    /// The newest of those that has taken effect.
    private var applied: UInt64 = 0

    /// Starts a load. Tickets from earlier calls no longer apply.
    mutating func begin() -> UInt64 {
        invalidate()
        return current
    }

    /// Drops the current ticket. The in-flight load can no longer apply,
    /// including when the view that started it has gone away.
    mutating func invalidate() {
        current &+= 1
        clock &+= 1
        applied = clock
    }

    /// Takes a place in line for a drop. Its URL arrives later, so nothing
    /// changes until `applyDrop`.
    mutating func beginDrop() -> UInt64 {
        clock &+= 1
        return clock
    }

    /// True when nothing newer than this drop has taken effect. A drop that
    /// replaces the file on screen also ends the load in flight. A drop still
    /// waiting for its URL is not affected.
    mutating func applyDrop(_ drop: UInt64, replacesFile: Bool) -> Bool {
        guard drop > applied else { return false }
        applied = drop
        if replacesFile { current &+= 1 }
        return true
    }

    /// True only for the ticket `begin()` returned most recently, and only
    /// when that load has not been cancelled. A false result must not change
    /// the window or Recents.
    func canApply(ticket: UInt64, isCancelled: Bool) -> Bool {
        !isCancelled && ticket != 0 && ticket == current
    }
}
