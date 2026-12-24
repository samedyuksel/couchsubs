// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import XCTest
@testable import CouchSubs

/// Sahte paket sunucusu: istekleri kaydeder, yol başına yanıt verir.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responses: [String: (Int, Data)] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let (status, body) = Self.responses[request.url!.path] ?? (404, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class PackStoreTests: XCTestCase {
    private var directory: URL!
    private var session: URLSession!
    private let base = URL(string: "https://packs.test")!
    private let pack = Data(#"{"format":1,"id":"demo","title":"Demo","entries":{"\#(PackKey.key("Hello there, my friend.")!)":"Merhaba dostum."}}"#.utf8)

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: configuration)
        StubProtocol.requests = []
        StubProtocol.responses = [:]
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    /// Sunucunun biçimi: sürüm artan bir sayı (server/packs/scripts/build-index.mjs).
    private func manifest(sha: String) -> Data {
        Data(#"{"packs":[{"id":"demo","title":"Demo","version":1,"sha256":"\#(sha)","size":10,"entries":1}]}"#.utf8)
    }

    private func store(now: Date = Date()) -> PackStore {
        PackStore(baseURL: base, directory: directory, session: session, now: { now })
    }

    func testDownloadsVerifiedPackWithoutAnAccount() async throws {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = store()
        let downloaded = try await store.refresh(force: true)
        XCTAssertEqual(downloaded, 1)
        let file = store.filesDirectory.appendingPathComponent("demo.json.gz")
        XCTAssertEqual(try Data(contentsOf: file), pack)
        // Paketler ücretsiz: istekler kimlik taşımaz.
        XCTAssertTrue(StubProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
        // Kütüphane indirilen paketi okur.
        let library = GamePackLibrary(bundled: nil, user: store.filesDirectory)
        XCTAssertEqual(library.packs.map(\.id), ["demo"])
    }

    func testUnchangedPackIsNotDownloadedAgain() async throws {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = store()
        try await store.refresh(force: true)
        StubProtocol.requests = []
        let second = try await store.refresh(force: true)
        XCTAssertEqual(second, 0)
        XCTAssertEqual(StubProtocol.requests.map { $0.url!.path }, ["/v1/packs"])
    }

    func testChecksumMismatchKeepsFileOut() async {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: String(repeating: "0", count: 64)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = store()
        do {
            try await store.refresh(force: true)
            XCTFail("SHA-256 tutmadı")
        } catch {
            XCTAssertEqual(error as? PackStore.Failure, .badChecksum("demo"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.filesDirectory.appendingPathComponent("demo.json.gz").path))
    }

    func testServerErrorsAreReported() async {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (404, Data())
        do {
            try await store().refresh(force: true)
            XCTFail("paket yok")
        } catch {
            XCTAssertEqual(error as? PackStore.Failure, .server(404))
        }
    }

    /// İndirilen paket, uygulamayla gelen aynı kimlikli paketin yerine geçer; sunucu yoksa uygulamayla gelen kalır.
    /// Bir paket inmeyince (ör. 429) sıradaki paketler yine iner, inenler bir daha indirilmez; yalnız inemeyen yeniden denenir.
    func testOneFailingPackDoesNotBlockTheOthers() async throws {
        let other = Data(#"{"format":1,"id":"gta-6","title":"GTA VI","entries":{"\#(PackKey.key("Hello there, my friend.")!)":"Merhaba dostum."}}"#.utf8)
        StubProtocol.responses["/v1/packs"] = (200, Data(#"{"packs":[{"id":"demo","title":"Demo","version":1,"sha256":"\#(PackStore.sha256(pack))"},{"id":"gta-6","title":"GTA VI","version":5,"sha256":"\#(PackStore.sha256(other))"}]}"#.utf8))
        StubProtocol.responses["/v1/packs/demo"] = (429, Data())
        StubProtocol.responses["/v1/packs/gta-6"] = (200, other)
        let store = store()
        do {
            try await store.refresh(force: true)
            XCTFail("demo inmedi")
        } catch {
            XCTAssertEqual(error as? PackStore.Failure, .server(429))
        }
        XCTAssertEqual(try Data(contentsOf: store.filesDirectory.appendingPathComponent("gta-6.json.gz")), other)
        let partial = await store.lastDownloadCount
        XCTAssertEqual(partial, 1)
        let stillDue = await store.needsRefresh()
        XCTAssertTrue(stillDue)
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        StubProtocol.requests = []
        let downloaded = try await store.refresh(force: false)
        XCTAssertEqual(downloaded, 1)
        XCTAssertEqual(StubProtocol.requests.map { $0.url!.path }, ["/v1/packs", "/v1/packs/demo"])
    }

    func testDownloadedPackReplacesBundledOne() async throws {
        let bundled = directory.appendingPathComponent("bundled", isDirectory: true)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        let old = Data(#"{"format":1,"id":"demo","title":"Demo (eski)","entries":{"\#(PackKey.key("Hello there, my friend.")!)":"Eski."}}"#.utf8)
        try old.write(to: bundled.appendingPathComponent("demo.json"))
        let store = store()
        let library = GamePackLibrary(bundled: bundled, user: store.filesDirectory)
        XCTAssertEqual(library.packs.map(\.title), ["Demo (eski)"])
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        try await store.refresh(force: true)
        library.reload()
        XCTAssertEqual(library.packs.map(\.title), ["Demo"])
        XCTAssertEqual(library.match("Hello there, my friend.")?.text, "Merhaba dostum.")
    }

    private func storeWithBundled(_ hashes: [String: String]) -> PackStore {
        PackStore(baseURL: base, directory: directory, session: session, bundledHashes: { hashes })
    }

    /// Uygulamayla gelen sürüm sunucudakiyle aynıysa paket indirilmez (Android ile aynı); sunucuda yenisi çıkınca iner.
    func testBundledPackIsNotDownloadedUntilTheServerHasANewerOne() async throws {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack).uppercased()))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = storeWithBundled(["demo": PackStore.sha256(pack)])
        let first = try await store.refresh(force: true)
        XCTAssertEqual(first, 0)
        XCTAssertEqual(StubProtocol.requests.map { $0.url!.path }, ["/v1/packs"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.filesDirectory.appendingPathComponent("demo.json.gz").path))
        var lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncel: 1 paket değişmedi"])
        let replaced = await store.lastReplacedByBundled
        XCTAssertEqual(replaced, 0)

        let newer = Data(#"{"format":1,"id":"demo","title":"Demo","entries":{"\#(PackKey.key("Hello there, my friend.")!)":"Yeni."}}"#.utf8)
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(newer)))
        StubProtocol.responses["/v1/packs/demo"] = (200, newer)
        let second = try await store.refresh(force: true)
        XCTAssertEqual(second, 1)
        lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncellendi: demo (güncellendi)"])
        XCTAssertEqual(try Data(contentsOf: store.filesDirectory.appendingPathComponent("demo.json.gz")), newer)
    }

    /// Uygulama güncellemesi sunucudaki sürümü getirdi: indirilmiş eski kopya silinir (yoksa uygulamayla gelenin yerine
    /// geçmeyi sürdürür) ve kitaplığın yeniden okunması istenir.
    func testDownloadedCopyGivesWayToTheSameBundledVersion() async throws {
        let old = Data(#"{"format":1,"id":"demo","title":"Demo","entries":{"\#(PackKey.key("Hello there, my friend.")!)":"Eski."}}"#.utf8)
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(old)))
        StubProtocol.responses["/v1/packs/demo"] = (200, old)
        try await store().refresh(force: true)
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.requests = []
        let updated = storeWithBundled(["demo": PackStore.sha256(pack)])
        let downloaded = try await updated.refresh(force: true)
        XCTAssertEqual(downloaded, 0)
        XCTAssertEqual(StubProtocol.requests.map { $0.url!.path }, ["/v1/packs"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: updated.filesDirectory.appendingPathComponent("demo.json.gz").path))
        let replaced = await updated.lastReplacedByBundled
        XCTAssertEqual(replaced, 1)
    }

    func testBundledHashesReadPackFiles() throws {
        let bundled = directory.appendingPathComponent("bundled", isDirectory: true)
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        try pack.write(to: bundled.appendingPathComponent("gta-6.json.gz"))
        try Data("not".utf8).write(to: bundled.appendingPathComponent("README.md"))
        XCTAssertEqual(PackStore.bundledHashes(in: bundled), ["gta-6": PackStore.sha256(pack)])
        XCTAssertEqual(PackStore.bundledHashes(in: nil), [:])
    }

    func testRefreshIsDaily() async throws {
        StubProtocol.responses["/v1/packs"] = (200, Data(#"{"packs":[]}"#.utf8))
        let start = Date()
        try await store(now: start).refresh(force: true)
        let soon = await store(now: start.addingTimeInterval(6 * 3600)).needsRefresh()
        XCTAssertFalse(soon)
        let later = await store(now: start.addingTimeInterval(25 * 3600)).needsRefresh()
        XCTAssertTrue(later)
        // Yeni oyun: on dakikadan eski bakış yenilenir.
        let forGame = await store(now: start.addingTimeInterval(11 * 60)).needsRefresh(maxAge: PackStore.gameCheckInterval)
        XCTAssertTrue(forGame)
        StubProtocol.requests = []
        try await store(now: start.addingTimeInterval(6 * 3600)).refresh()
        XCTAssertTrue(StubProtocol.requests.isEmpty, "gün dolmadan istek yok")
    }

    func testRemovedPackIsDeletedFromCache() async throws {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = store()
        try await store.refresh(force: true)
        StubProtocol.responses["/v1/packs"] = (200, Data(#"{"packs":[]}"#.utf8))
        try await store.refresh(force: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.filesDirectory.appendingPathComponent("demo.json.gz").path))
    }

    /// #1465: değişmeyen paket yeniden inmez; inerse nedeni günlükte yazar (Android ile aynı satırlar).
    func testRedownloadReasonsAreLogged() async throws {
        StubProtocol.responses["/v1/packs"] = (200, manifest(sha: PackStore.sha256(pack)))
        StubProtocol.responses["/v1/packs/demo"] = (200, pack)
        let store = store()
        try await store.refresh(force: true)
        var lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncellendi: demo (yeni)"])
        try await store.refresh(force: true)
        lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncel: 1 paket değişmedi"])
        // Diskte bozulan paket yeniden iner, nedeni yazar.
        try Data("bozuk".utf8).write(to: store.filesDirectory.appendingPathComponent("demo.json.gz"))
        try await store.refresh(force: true)
        lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncellendi: demo (dosya bozuktu)"])
        try FileManager.default.removeItem(at: store.filesDirectory.appendingPathComponent("demo.json.gz"))
        try await store.refresh(force: true)
        lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncellendi: demo (dosya yoktu)"])
        // Süresi gelmediği için bakılmadıysa yazacak satır yok.
        try await store.refresh()
        lines = await store.lastLogLines
        XCTAssertEqual(lines, [])
        StubProtocol.responses["/v1/packs"] = (200, Data(#"{"packs":[]}"#.utf8))
        try await store.refresh(force: true)
        lines = await store.lastLogLines
        XCTAssertEqual(lines, ["Paketler güncellendi: demo (kaldırıldı)"])
    }

    func testLogLinesMatchAndroid() {
        XCTAssertEqual(PackStore.logLines(downloaded: ["gta-6"], removed: ["rdr2"], failed: [], unchanged: 3,
                                          reasons: ["gta-6": "güncellendi"]),
                       ["Paketler güncellendi: gta-6 (güncellendi), rdr2 (kaldırıldı)"])
        XCTAssertEqual(PackStore.logLines(downloaded: [], removed: [], failed: ["gta-6"], unchanged: 0,
                                          reasons: ["gta-6": "dosya yoktu"]),
                       ["Paketler inemedi: gta-6 (dosya yoktu)"])
    }
}
