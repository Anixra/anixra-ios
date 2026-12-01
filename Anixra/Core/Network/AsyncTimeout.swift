import Foundation

struct TimeoutError: LocalizedError, Sendable {
    let seconds: Double

    var errorDescription: String? {
        "Сервер не ответил за \(Int(seconds)) с. Проверьте соединение и повторите."
    }
}

/// Races an operation against a hard deadline.
///
/// `URLRequest.timeoutInterval` covers the socket, but it does not cover every
/// wait (mirror fallback, extractor work, a suspended task). This watchdog
/// guarantees that every visible loading state reaches a terminal result.
func withTimeout<T: Sendable>(
    seconds: Double,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw TimeoutError(seconds: seconds)
        }
        defer { group.cancelAll() }
        guard let value = try await group.next() else {
            throw TimeoutError(seconds: seconds)
        }
        return value
    }
}

func descriptiveMessage(for error: Error) -> String {
    if error is CancellationError { return "Запрос отменён" }
    if let localized = error as? LocalizedError, let description = localized.errorDescription {
        return description
    }
    return error.localizedDescription
}
