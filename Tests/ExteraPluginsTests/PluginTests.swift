import Foundation
import XCTest
@testable import ExteraPlugins

final class PluginTests: XCTestCase {
    func package(_ id: String = "test.plugin", _ source: String = "function(text) { return text; }") -> PluginPackage {
        PluginPackage(apiVersion: 1, id: id, name: "Test", version: "1.0", author: "Tests",
                      description: "Fixture", permissions: [PluginPackage.textPermission], source: source)
    }

    func testPackageValidation() throws {
        let data = try JSONEncoder().encode(package())
        XCTAssertEqual(try PluginPackage.decode(data), package())
        XCTAssertThrowsError(try package("../escape").validate())
        XCTAssertThrowsError(try PluginPackage.decode(Data(repeating: 32, count: PluginPackage.maximumBytes + 1)))
        let unsupported = PluginPackage(apiVersion: 2, id: "test.plugin", name: "Test", version: "1", author: "Test",
                                        description: "", permissions: ["network"], source: "function(t){return t}")
        XCTAssertThrowsError(try unsupported.validate())
    }

    func testImportReplaceRevokePersistRemove() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PluginStore(directory: directory)
        try store.install(package())
        XCTAssertTrue(store.enabledPackages.isEmpty)
        try store.setEnabled(true, id: "test.plugin")
        XCTAssertEqual(PluginStore(directory: directory).enabledPackages.count, 1)
        try store.install(package("test.plugin", "function(t) { return t + '!'; }"))
        XCTAssertTrue(PluginStore(directory: directory).enabledPackages.isEmpty)
        try store.remove(id: "test.plugin")
        XCTAssertTrue(PluginStore(directory: directory).plugins.isEmpty)
    }

    func testCorruptStoreNeverOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("plugins.json")
        try Data("broken".utf8).write(to: file)
        let store = PluginStore(directory: directory)
        XCTAssertNotNil(store.loadError)
        XCTAssertTrue(store.enabledPackages.isEmpty)
        XCTAssertThrowsError(try store.install(package()))
        XCTAssertEqual(try String(contentsOf: file), "broken")
    }

    func testDeterministicOrderUnicodeAndCancellation() throws {
        let a = package("aaa.plugin", "function(t) { return t + '🌍'; }")
        let b = package("bbb.plugin", "function(t) { return '[' + t + ']'; }")
        XCTAssertEqual(try PluginRuntime.evaluate("Привет", packages: [b, a]), .text("[Привет🌍]"))
        let cancel = package("aaa.cancel", "function(t) { return null; }")
        let fail = package("zzz.failure", "function(t) { throw Error('do not run'); }")
        XCTAssertEqual(try PluginRuntime.evaluate("Hi", packages: [fail, cancel]), .cancel)
    }

    func testInvalidAndThrowingPluginsBlockSend() {
        for source in ["function(", "42", "{}", "function(t) { throw Error(t); }", "function(t) { return 42; }",
                       "function(t) {}", "function(t) { return ''; }", "async function(t) { return t; }",
                       "function(t) { return 'x'.repeat(16385); }"] {
            XCTAssertThrowsError(try PluginRuntime.evaluate("private text", packages: [package("bad.plugin", source)]))
        }
    }

    func testNoNativeBridgeAndFreshGlobals() throws {
        let probe = package("aaa.probe", "function(t) { globalThis.secret = 1; return [typeof fetch, typeof require, typeof window, typeof process].join(','); }")
        let isolated = package("bbb.probe", "function(t) { return t + ',' + typeof secret; }")
        XCTAssertEqual(try PluginRuntime.evaluate("x", packages: [probe, isolated]),
                       .text("undefined,undefined,undefined,undefined,undefined"))
    }

    func testAsyncCompletionOnMainThread() {
        let done = expectation(description: "transform")
        PluginRuntime().transform("Hi", packages: [package()]) { result in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(try? result.get(), .text("Hi"))
            done.fulfill()
        }
        wait(for: [done], timeout: 3)
    }

    func testTimeoutCompletesOnceAndTripsCircuit() {
        let runtime = PluginRuntime(timeout: 0.01)
        let done = expectation(description: "timeout")
        done.assertForOverFulfill = true
        let rejected = expectation(description: "circuit")
        // Bounded busy loop verifies the watchdog without leaving an infinite worker in the test process.
        runtime.transform("x", packages: [package("slow.plugin", "function(t) { let end = Date.now() + 200; while (Date.now() < end) {} return t; }")]) { result in
            guard case .failure = result else { XCTFail("Expected timeout"); return }
            done.fulfill()
            runtime.transform("x", packages: [self.package()]) { second in
                guard case .failure = second else { XCTFail("Expected unavailable runtime"); return }
                rejected.fulfill()
            }
        }
        wait(for: [done, rejected], timeout: 3)
        let settled = expectation(description: "late worker settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        wait(for: [settled], timeout: 1)
    }
}
