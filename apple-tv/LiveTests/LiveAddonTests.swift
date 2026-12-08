import XCTest
@testable import SittingRoomTV

/// Explicit opt-in via project-live.yml; absent from the routine test target.
/// Uses public metadata only, without credentials or torrent/media downloads.
nonisolated final class LiveAddonTests: XCTestCase {
    @MainActor private func waitForModel(
        _ service: NativeCoreService, stage: String,
        accepts: (CoreSnapshot.Model) -> Bool
    ) async throws -> CoreSnapshot.Model {
        let deadline = ContinuousClock.now.advanced(by: .seconds(25))
        while ContinuousClock.now < deadline {
            if let model = try await service.snapshot().model, accepts(model) { return model }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw NSError(domain: "LiveAddonProbe", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Timed out during \(stage)"])
    }

    @MainActor func testPublicManifestCatalogAndMatchingMetadata() async throws {
        let service = NativeCoreService()
        do {
            try await service.start()
            _ = try await waitForModel(service, stage: "startup") { !$0.stopped }
            try await service.loadAddon("https://v3-cinemeta.strem.io/manifest.json")
            let manifest = try await waitForModel(service, stage: "manifest") {
                $0.addon?.status == .ready && $0.pendingEffects == 0
            }
            XCTAssertEqual(manifest.addonSequence, 1)
            XCTAssertEqual(manifest.addon?.id, "com.linvo.cinemeta")
            if manifest.addon?.installed != true {
                try await service.installAddon(expectedRevision: manifest.revision)
            }
            let installed = try await waitForModel(service, stage: "installation") {
                $0.addon?.installed == true && !$0.catalogs.isEmpty && $0.pendingEffects == 0
            }
            let movie = try XCTUnwrap(installed.catalogs.first { $0.kind == "movie" })
            try await service.loadCatalog(index: movie.index, expectedRevision: installed.revision)
            let catalog = try await waitForModel(service, stage: "catalog") {
                $0.catalog?.status == .ready && $0.catalog?.items.isEmpty == false
            }
            let first = try XCTUnwrap(catalog.catalog?.items.first)
            try await service.loadDetails(index: 0, expectedRevision: catalog.revision)
            let metadata = try await waitForModel(service, stage: "metadata") { $0.details?.status == .ready }
            XCTAssertEqual(metadata.details?.id, first.id)
            XCTAssertEqual(metadata.details?.kind, first.kind)
            XCTAssertFalse(try XCTUnwrap(metadata.details?.name).isEmpty)
            XCTAssertFalse(metadata.authenticated)
            try await service.stop()
        } catch {
            try? await service.stop()
            throw error
        }
    }
}
