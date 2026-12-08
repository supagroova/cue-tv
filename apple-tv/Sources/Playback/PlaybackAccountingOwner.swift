import Foundation
import Observation

nonisolated struct PlaybackReposition: Sendable {
    let id: UUID
    let target: Int

    func hasArrived(at time: Int, duration: Int, acknowledgedBy applied: PlaybackReposition?) -> Bool {
        guard applied?.id == id, time >= 0 else { return false }
        let bounded = duration > 0 ? min(target, duration) : target
        return abs(time - bounded) <= 500
    }
}

/// Classifies decoder observations before they reach Core. The decoder's seek
/// marker remains pending until its observed clock reaches the requested region.
@MainActor @Observable
final class PlaybackAccountingOwner {
    enum State { case playing, paused, other }
    private let queue: PlaybackAccountingQueue
    private let resumeReceipt: PlaybackResumeReceipt
    private(set) var initialProgress: CorePlaybackProgress?
    private let now: @MainActor () -> ContinuousClock.Instant
    private var nextCheckpoint: ContinuousClock.Instant
    private var started = false
    private var ready = false
    private var closing = false
    private var hasObservation = false
    private var decoder: UUID?
    private var lastTime: UInt64?
    private var lastPaused: Bool?
    private var repositionID: UUID?
    private var pendingTarget: Int?
    private var rejected: [PlaybackAccountingQueue.Operation]?
    var failed: Bool { queue.failed || rejected != nil }

    init(now: @escaping @MainActor () -> ContinuousClock.Instant = { .now },
         execute: @escaping @Sendable (CorePlaybackAction, UInt64, UInt64) async throws -> CorePlaybackProgress?) {
        self.now = now
        nextCheckpoint = now().advanced(by: .seconds(5))
        let receipt = PlaybackResumeReceipt()
        resumeReceipt = receipt
        queue = PlaybackAccountingQueue { action, time, duration in
            let progress = try await execute(action, time, duration)
            if action == .pause { try await receipt.capture(progress) }
        }
    }
    func start() async -> Bool {
        guard !closing else { return false }
        if !started {
            started = true
            guard queue.enqueue([.init(.start), .init(.pause)]) else { return false }
        }
        guard await queue.flush() else { return false }
        guard !closing, let progress = await resumeReceipt.value else { return false }
        guard !closing else { return false }
        initialProgress = progress
        ready = true
        return true
    }
    func flush() async -> Bool {
        guard await queue.flush() else { return false }
        return rejected == nil
    }
    /// Only the resource owner may activate a new decoder generation.
    func activateDecoder(_ token: UUID) {
        guard ready, !closing, decoder != token else { return }
        decoder = token; lastTime = nil; lastPaused = nil
        repositionID = nil; pendingTarget = nil
    }

    @discardableResult
    func sample(time: Int, duration: Int, state: State, decoder token: UUID,
                reposition: PlaybackReposition? = nil) -> Bool {
        guard ready, !closing, !failed, decoder == token else { return false }
        guard time >= 0 else { return true } // VLC reports a negative clock before timing exists.
        guard state != .other else { return true }
        let length = UInt64(max(0, duration))
        let position = length == 0 ? UInt64(time) : min(UInt64(time), length)
        if let reposition, reposition.id != repositionID {
            guard reposition.target >= 0 else { return false }
            repositionID = reposition.id; pendingTarget = reposition.target
        }
        var needsSeek = lastTime == nil || position < (lastTime ?? 0)
        if let target = pendingTarget {
            let bounded = length == 0 ? UInt64(target) : min(UInt64(target), length)
            let distance = position > bounded ? position - bounded : bounded - position
            guard distance <= 500 else { return true }
            needsSeek = true; pendingTarget = nil
        }
        var operations: [PlaybackAccountingQueue.Operation] = []
        let paused = state == .paused
        var saves = false
        if paused {
            if lastPaused != true || needsSeek {
                operations = [.init(.seek, time: position, duration: length), .init(.pause), .init(.checkpoint)]
                saves = true
            }
        } else {
            if lastPaused != false { operations.append(.init(.unpause)); needsSeek = true }
            operations.append(.init(needsSeek ? .seek : .played, time: position, duration: length))
            if needsSeek || now() >= nextCheckpoint { operations.append(.init(.checkpoint)); saves = true }
        }
        guard queue.enqueue(operations) else { rejected = operations; return false }
        if !operations.isEmpty { hasObservation = true }
        lastTime = position; lastPaused = paused
        if saves { nextCheckpoint = now().advanced(by: .seconds(5)) }
        return true
    }

    func close() async -> Bool {
        closing = true
        guard started else { return true }
        if queue.failed, !(await queue.retry()) { return false }
        guard await queue.flush() else { return false }
        if let rejected {
            guard queue.enqueue(rejected) else { return false }
            if !rejected.isEmpty { hasObservation = true }
            self.rejected = nil
            // Once admitted, the queue owns retries; retaining another copy would
            // replay the same seek/save group after a failed execution.
            guard await queue.flush() else { return false }
        }
        // Repeated close observes the sealed queue; it never starts another owner.
        // An owner started only to inspect resume must not overwrite that record.
        if !queue.enqueue(hasObservation ? .close : .retire) { return await queue.flush() }
        return await queue.flush()
    }
}

/// The first pause reads Core's restored clock without persisting or adding viewed
/// time. Later pause receipts must not replace the original Resume choice.
private actor PlaybackResumeReceipt {
    private(set) var value: CorePlaybackProgress?
    enum Failure: Error { case missingProgress }
    func capture(_ progress: CorePlaybackProgress?) throws {
        guard value == nil else { return }
        guard let progress else { throw Failure.missingProgress }
        value = progress
    }
}
