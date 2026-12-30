import Foundation

/// Limits how long a caller waits for work that may never finish.
@MainActor
public enum Deadline {
    public struct Exceeded: Error {}

    /// Runs `work` and stops waiting for it after `seconds`. A task group would not do: it waits for its children
    /// even when they ignore cancellation, which ScreenCaptureKit calls do.
    /// - Parameters:
    ///   - seconds: Longest time to wait.
    ///   - work: Work whose late result is dropped.
    /// - Returns: The result of `work`.
    /// - Throws: `Exceeded` when time runs out, else the error of `work`.
    public static func run<Value>(
        seconds: TimeInterval,
        _ work: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let race = Race<Value>()
        let worker = Task { @MainActor in
            do {
                race.finish(.success(try await work()))
            } catch {
                race.finish(.failure(error))
            }
        }
        let timer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            race.finish(.failure(Exceeded()))
        }
        defer {
            worker.cancel()
            timer.cancel()
        }
        return try await withCheckedThrowingContinuation { race.start($0) }
    }

    /// Hands the first of two results to the caller.
    @MainActor
    private final class Race<Value> {
        private var continuation: CheckedContinuation<Value, Error>?

        func start(_ continuation: CheckedContinuation<Value, Error>) {
            self.continuation = continuation
        }

        func finish(_ result: Result<Value, Error>) {
            continuation?.resume(with: result)
            continuation = nil
        }
    }
}
