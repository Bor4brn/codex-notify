import Foundation

public enum MainActorValueLoader {
    public actor State<Value: Sendable> {
        public struct Result: Sendable {
            public let value: Value
            public let wasMainActor: Bool
        }

        private var result: Result?
        private var waiters: [CheckedContinuation<Result, Never>] = []

        public init() {}

        public func awaitValue() async -> Result {
            if let result {
                return result
            }

            return await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }

        fileprivate func record(_ result: Result) {
            guard self.result == nil else {
                return
            }

            self.result = result
            let pendingWaiters = waiters
            waiters.removeAll()
            pendingWaiters.forEach { $0.resume(returning: result) }
        }
    }

    public static func load<Value: Sendable>(
        operation: @escaping @Sendable () async -> Value,
        apply: @escaping @MainActor @Sendable (Value) async -> Void
    ) {
        Task {
            let value = await operation()
            await apply(value)
        }
    }

    public static func load<Value: Sendable>(
        operation: @escaping @Sendable () async -> Value,
        state: State<Value>
    ) {
        load(operation: operation) { value in
            let result = State<Value>.Result(value: value, wasMainActor: true)
            await state.record(result)
        }
    }
}
