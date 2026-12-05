#if DEBUG
import SwiftUI
#if targetEnvironment(simulator)
import Darwin
import CoreFoundation
#endif

/// Installs an owned HTTP add-on through the real Core; never substitutes a UI snapshot.
struct JourneyFixtureView: View {
    @State private var model: StandaloneModel?
    @State private var failed = false
    @State private var cleared = false
    #if targetEnvironment(simulator)
    @State private var interruptionRegistered = false
    @State private var storageFault: PlaybackJourneyStorageFault?
    #endif
    var body: some View {
        Group {
            if cleared { Text("Journey storage cleared") }
            else if let model { StandaloneHome(model: model) }
            else if failed { Text("Journey fixture could not start") }
            else { ProgressView("Installing owned fixture…") }
        }
        .task {
            guard model == nil, !cleared else { return }
            var owner: NativeCoreService?
            do {
                let environment = ProcessInfo.processInfo.environment
                let service: NativeCoreService
                if let rawID = environment["CUE_JOURNEY_STORAGE"] {
                    guard let id = UUID(uuidString: rawID) else { throw CoreStorage.Failure.unsafeDirectory }
                    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("CueJourneyTests", isDirectory: true)
                    let storage = CoreStorage.account(id: id, root: root)
                    if environment["CUE_JOURNEY_CLEAR_STORAGE"] == "1" {
                        #if targetEnvironment(simulator)
                        try PlaybackJourneyStorageFault.restore(directory: root.appendingPathComponent(id.uuidString.lowercased()))
                        #endif
                        try await storage.removeUnopenedAccount()
                        cleared = true
                        return
                    }
                    #if targetEnvironment(simulator)
                    if environment["CUE_JOURNEY_ABRUPT_EXIT"] == "1", !interruptionRegistered {
                        // Test-only process boundary: SIGKILL cannot run lifecycle saves.
                        // The random storage namespace prevents another journey triggering it.
                        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                            kill(getpid(), SIGKILL)
                        }, "cue.journey.kill.\(id.uuidString)" as CFString, nil, .deliverImmediately)
                        interruptionRegistered = true
                    }
                    #endif
                    let persistence = try await storage.prepare()
                    #if targetEnvironment(simulator)
                    if environment["CUE_JOURNEY_SAVE_FAILURE"] == "1" {
                        storageFault = PlaybackJourneyStorageFault(directory: persistence.directory, namespace: id)
                    }
                    #endif
                    service = NativeCoreService(persistence: persistence)
                } else { service = NativeCoreService() }
                owner = service
                try await service.start()
                try await service.loadAddon("http://127.0.0.1:42427/manifest.json")
                var installed = false
                for _ in 0..<100 {
                    try Task.checkCancellation()
                    let state = try await service.snapshot()
                    if let state = state.model, state.addon?.status == .ready {
                        if state.addon?.installed == true {
                            model = StandaloneModel(service: service)
                            return
                        }
                        if !installed {
                            try await service.installAddon(expectedRevision: state.revision)
                            installed = true
                        }
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                throw NativeCoreService.Failure.requestTimeout
            } catch {
                try? await owner?.stop()
                failed = true
            }
        }
    }
}
#endif

#if DEBUG && targetEnvironment(simulator)
/// Real filesystem failure restricted to a randomly namespaced simulator fixture.
nonisolated private final class PlaybackJourneyStorageFault {
    let directory: URL
    let failName: CFNotificationName
    let restoreName: CFNotificationName
    init(directory: URL, namespace: UUID) {
        self.directory = directory
        failName = CFNotificationName("cue.journey.storage.fail.\(namespace.uuidString)" as CFString)
        restoreName = CFNotificationName("cue.journey.storage.restore.\(namespace.uuidString)" as CFString)
        for name in [failName, restoreName] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, name, _, _ in
                    guard let observer, let name else { return }
                    let fault = Unmanaged<PlaybackJourneyStorageFault>.fromOpaque(observer).takeUnretainedValue()
                    do {
                        if name == fault.failName {
                            let held = fault.directory.appendingPathExtension("held")
                            try FileManager.default.moveItem(at: fault.directory, to: held)
                            try Data("owned fixture storage fault".utf8).write(to: fault.directory)
                        } else { try PlaybackJourneyStorageFault.restore(directory: fault.directory) }
                        // Acknowledgement follows the actual filesystem operation, not a timer.
                        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(((name.rawValue as String) + ".done") as CFString), nil, nil, true)
                    } catch { /* No acknowledgement: the test must fail rather than assume injection. */ }
                }, name.rawValue, nil, .deliverImmediately)
        }
    }
    static func restore(directory: URL) throws {
        let held = directory.appendingPathExtension("held")
        guard FileManager.default.fileExists(atPath: held.path) else { return }
        if FileManager.default.fileExists(atPath: directory.path) {
            guard try Data(contentsOf: directory) == Data("owned fixture storage fault".utf8) else {
                throw CoreStorage.Failure.unsafeDirectory
            }
            try FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.moveItem(at: held, to: directory)
    }
    deinit {
        for name in [failName, restoreName] {
            CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(), name, nil)
        }
    }
}
#endif
