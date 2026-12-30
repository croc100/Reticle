import Foundation

/// Runs a Vision request on a background queue and hands back its result once.
///
/// Vision reports a failed request twice: through the request's completion
/// handler, and by throwing from `perform`. Resuming a continuation from both
/// crashes the app, so requests run without a handler and are read afterwards.
enum VisionRunner {

    private struct Box<Value>: @unchecked Sendable { let value: Value }

    static func run<Value>(_ work: @escaping () throws -> Value) async throws -> Value {
        let work = Box(value: work)
        let result: Box<Value> = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { Box(value: try work.value()) })
            }
        }
        return result.value
    }
}
