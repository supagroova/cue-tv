import Foundation
import Testing
@testable import SittingRoomTV

@Test func appleBrokerAcceptsMissingNameWithoutLosingIdentity() throws {
    let data = Data(#"{"user":{"token":"fixture-token","sub":"fixture-sub","email":"relay@example.test"}}"#.utf8)
    let result = try #require(try AppleSignInBroker.decode(data))
    #expect(result.token == "fixture-token")
    #expect(result.sub == "fixture-sub")
    #expect(result.email == "relay@example.test")
    #expect(result.name == "")
}
@Test func appleBrokerRejectsInvalidCredentialsAndBoundsResponse() throws {
    #expect(try AppleSignInBroker.decode(Data(#"{"user":null}"#.utf8)) == nil)
    for payload in [#"{"user":{"token":"","sub":"s","email":"","name":""}}"#,
                    #"{"user":{"token":"t","sub":"s\n","email":"","name":""}}"#] {
        #expect(throws: (any Error).self) { try AppleSignInBroker.decode(Data(payload.utf8)) }
    }
    #expect(throws: (any Error).self) { try AppleSignInBroker.decode(Data(repeating: 32, count: 32769)) }
}
@Test func appleBrokerUsesFreshPrivateStateAndFixedOfficialOrigin() {
    let first = AppleSignInBroker(), second = AppleSignInBroker()
    #expect(first.state != second.state)
    #expect(first.state.count == 32)
    #expect(first.state.allSatisfy { $0.isHexDigit })
    #expect(first.loginURL.scheme == "https")
    #expect(first.loginURL.host == "www.strem.io")
    #expect(first.loginURL.path == "/login-apple/" + first.state)
}

@Test func cancelledAppleBrokerCannotReturnCredentials() async {
    let broker = AppleSignInBroker()
    let attempt = Task { try await broker.credentials() }
    attempt.cancel()
    do {
        _ = try await attempt.value
        Issue.record("Cancelled broker returned credentials")
    } catch { #expect(error is CancellationError) }
}
