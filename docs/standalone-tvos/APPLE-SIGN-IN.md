# Apple sign-in on the simulator

Cue TV's initial sign-in screen offers **Continue with Apple** alongside email/password.
Select it, scan the QR code on a phone, and complete the existing Stremio Apple login.
Keep Cue TV open while authenticating. The local attempt times out after three minutes;
Cancel stops polling and returns to the guest session. A new attempt creates a fresh code.
Do not share the QR code or its URL: its random state identifies the pending login.

## Implementation

This uses Stremio's existing Apple broker, not a separate Apple OAuth client belonging
to Cue TV. The protocol is documented by the official Stremio Web implementation:
[useAppleLogin.ts](https://github.com/Stremio/stremio-web/blob/4181c3b28d3c36933369e1dd846fc2e123a6b936/src/routes/Intro/useAppleLogin.ts)
and [useSocialLogin.ts](https://github.com/Stremio/stremio-web/blob/4181c3b28d3c36933369e1dd846fc2e123a6b936/src/routes/Intro/useSocialLogin.ts).
The official [Stremio login page](https://www.stremio.com/login) also offers Apple login.

Cue TV creates a random state, displays the official HTTPS login URL, then polls the
fixed official broker origin. Redirects are rejected; responses and fields are bounded.
Cancellation is checked before credentials can be returned. Tokens never enter UI
snapshots or diagnostics. The existing pinned Core `AuthRequest::Apple` exchanges
broker credentials; the existing account owner verifies identity, persists encrypted
state and selects the account. No external dependency or Apple client secret is added.

## Verification and limits

The native authentication fixture verifies the Apple endpoint and all four request
fields, encrypted reopening, identity protection and snapshot redaction. Its token
assertion fails when the outgoing token is deliberately corrupted. FFI tests reject
malformed and oversized input. Swift tests cover broker response validation, fresh
states, missing names and cancellation. The simulator UI test opens Apple sign-in,
cancels, and verifies the guest screen returns.

Real Apple authentication and basic library navigation were confirmed with the account
owner on 2026-12-07. Large-library coverage remains pending. Do not publish real account screenshots, QR URLs,
email addresses, library contents or credentials as test artifacts.

This change covers initial sign-in. The separate expired-session **Sign in again** flow
still accepts email/password only; Apple-based in-place refresh retaining pending sync
is follow-up work. Do not sign out to bypass that limitation if pending changes exist.
Physical Apple TV authentication, focus and playback checks remain pending.

## Local checks — 7 December 2026

Working directory: `.agent-work/phase7`; base `9e2f9bb441fe4d6d474d74d4acbc61749c3110e8`.
Commands use the repository's pinned Rust/toolchain configuration and simulator
`2058C8D1-FCB2-4384-ACD2-B86EF556BE60` (tvOS 26.5).

- `cargo +1.100.0 test --locked --manifest-path native/cue-core/Cargo.toml`:
  123 tests passed; receipt `ce9d49e5308e4f64b9c7f77fda2a1300`.
- After deliberately corrupting the Apple token, the new authentication test failed
  at the literal token assertion and authentication result. Restored source then passed
  all five auth tests; receipt `c127ff1deb674428adc61f5c25e54a09`.
- `bash scripts/fixtures/check-simulator.sh 'platform=tvOS Simulator,id=2058C8D1-FCB2-4384-ACD2-B86EF556BE60' ci`:
  89 unit tests and 12 UI tests passed; receipt `3c5ca5e9215d46cabaac7a7cafc3e819`.
- After adding broker cancellation coverage and refining QR presentation, the same
  wrapper with `unit` passed 90 tests; receipt `89bc69eb840c44d8af4d310362a554be`.
- `make check`: harness structure and 29 harness tests passed.

The first simulator compile caught a missing inner `try` in a new Swift Testing
assertion; it was corrected before the successful runs. These are local results,
not a claim of real Apple account completion or physical-device validation.

Manual simulator inspection confirmed rounded focus edges for My library and
Popular movie pills. The QR screen and Cancel were visible; truncated instructions
were shortened and given explicit multiline layout. No real account was used.

Final targeted simulator command: `xcodebuild -project apple-tv/SittingRoomTV.xcodeproj
-scheme SittingRoomTV -configuration Debug -derivedDataPath .agent-work/DerivedData
CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
AppIdentifierPrefix=CueTVSimulator. -destination 'platform=tvOS Simulator,id=2058C8D1-FCB2-4384-ACD2-B86EF556BE60'
-only-testing:SittingRoomTVUITests/PlaybackLabTests/testSignInFormCancelsBackToGuest test`
passed (receipt `32b4d4862a2f46f19f322beb4b1fa69d`). Manual inspection then confirmed
both instruction lines, the QR code and Cancel fit. The simulator is left at the
initial sign-in form so the owner can start a fresh private attempt.
