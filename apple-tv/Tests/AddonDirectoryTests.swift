import Foundation
import Testing
@testable import SittingRoomTV

@Test func addonDirectoryFiltersUnsafeTransportsAndKeepsConfigurationHints() throws {
    let input = Data(#"{"addons":[{"transportUrl":"https://example.test/manifest.json","manifest":{"id":"a","name":"Example","description":"Description","resources":["catalog",{"name":"stream"}],"behaviorHints":{"configurable":true,"configurationRequired":true}}},{"transportUrl":"file:///private/manifest.json","manifest":{"id":"b","name":"Unsafe"}},{"transportUrl":"https://user:secret@example.test/manifest.json","manifest":{"id":"c","name":"Credentials"}},{"transportUrl":"https://example.test/manifest.json","manifest":{"id":"a","name":"Duplicate"}}]}"#.utf8)
    let entries = try AddonDirectory.decode(input)
    #expect(entries.count == 1)
    let entry = try #require(entries.first)
    #expect(entry.name == "Example")
    #expect(entry.streams)
    #expect(entry.configurationRequired)
    #expect(entry.configurationURL?.absoluteString == "https://example.test/configure")
}
@Test func addonDirectoryRejectsInvalidOrOversizedResponses() {
    for input in [Data("{}".utf8), Data(repeating: 32, count: 2_097_153)] {
        #expect(throws: (any Error).self) { try AddonDirectory.decode(input) }
    }
}
