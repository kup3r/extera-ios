import Foundation
import JavaScriptCore

public enum TextHookResult: Equatable {
    case text(String)
    case cancel
}

/// Experimental trusted-code runtime, NOT a security sandbox. No native objects are exported.
/// A timeout stops accepting work, but JavaScriptCore has no public API to kill an evaluation.
/// One serial worker per application bounds stuck workers; restart after a timeout.
public final class PluginRuntime {
    private let worker = DispatchQueue(label: "app.extera.plugins", qos: .userInitiated)
    private let lock = NSLock()
    private var unavailable = false
    private let timeout: TimeInterval
    public static let maximumTextLength = 16384

    public init(timeout: TimeInterval = 0.5) { self.timeout = timeout }

    /// Completion is always delivered once on the main queue. Errors never fall through to sending.
    public func transform(_ text: String, packages: [PluginPackage], completion: @escaping (Result<TextHookResult, Error>) -> Void) {
        guard !packages.isEmpty else {
            DispatchQueue.main.async { completion(.success(.text(text))) }
            return
        }
        lock.lock()
        let isUnavailable = unavailable
        lock.unlock()
        guard !isUnavailable else {
            DispatchQueue.main.async { completion(.failure(PluginError.unavailable)) }
            return
        }
        let gate = CompletionGate(completion)
        let watchdog = DispatchWorkItem { [self] in
            if gate.finish(.failure(PluginError.timeout)) {
                lock.lock()
                unavailable = true
                lock.unlock()
            }
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        worker.async {
            guard !gate.isFinished else { return }
            let result = Result { try Self.evaluate(text, packages: packages, isCancelled: { gate.isFinished }) }
            if gate.finish(result) { watchdog.cancel() }
        }
    }

    static func evaluate(_ text: String, packages: [PluginPackage], isCancelled: () -> Bool = { false }) throws -> TextHookResult {
        guard text.utf16.count <= maximumTextLength, packages.count <= PluginStore.maximumPlugins,
              Set(packages.map(\.id)).count == packages.count else {
            throw PluginError.invalid("Text or plugin count exceeds runtime limits.")
        }
        var current = text
        for package in packages.sorted(by: { $0.id < $1.id }) {
            if isCancelled() { throw PluginError.timeout }
            try package.validate()
            // Fresh VM and context for each invocation: no cross-plugin globals or persisted message text.
            let machine = JSVirtualMachine()!
            let context = JSContext(virtualMachine: machine)!
            var threw = false
            context.exceptionHandler = { _, _ in threw = true }
            // Plugin file evaluates to a synchronous function: text -> string | null.
            let hook = context.evaluateScript("\"use strict\";\n(\(package.source)\n)")
            guard !threw, let hook, hook.isObject else { throw PluginError.execution(package.id) }
            // Calling a non-function raises a JS exception and is rejected below.
            let output = hook.call(withArguments: [current])
            guard !threw, let output else { throw PluginError.execution(package.id) }
            if output.isNull { return .cancel }
            guard output.isString, let updated = output.toString(),
                  !updated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  updated.utf16.count <= maximumTextLength else { throw PluginError.execution(package.id) }
            current = updated
        }
        return .text(current)
    }
}

private final class CompletionGate {
    private let lock = NSLock()
    private var finished = false
    private let completion: (Result<TextHookResult, Error>) -> Void
    init(_ completion: @escaping (Result<TextHookResult, Error>) -> Void) { self.completion = completion }
    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }
    @discardableResult func finish(_ result: Result<TextHookResult, Error>) -> Bool {
        lock.lock()
        guard !finished else { lock.unlock(); return false }
        finished = true
        lock.unlock()
        DispatchQueue.main.async { self.completion(result) }
        return true
    }
}
