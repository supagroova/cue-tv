import SwiftUI
import CoreImage.CIFilterBuiltins

struct AccountSignInView: View {
    @Bindable var model: AccountSignInModel
    let home: StandaloneModel
    let onClose: @MainActor () -> Void
    let onSuccess: @MainActor () -> Void
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Sign in to Stremio").font(.largeTitle)
            if let url = model.appleLoginURL {
                Text("Continue with Apple on your phone").font(.title2)
                Text("Scan with your phone to sign in to Stremio.\nKeep this screen open. Expires in three minutes.")
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                if let image = qrCode(url) {
                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 280, height: 280).padding(16).background(Color.white)
                        .accessibilityLabel("Apple sign-in QR code")
                }
                Text(url.absoluteString).font(.caption)
                    .accessibilityIdentifier("apple-login-url")
            } else {
                Button("Continue with Apple") { password = ""; model.submitApple(home: home, onSuccess: onSuccess) }
                    .disabled(model.busy).accessibilityIdentifier("account-signin-apple")
                Text("Or use your Stremio email and password").font(.caption)
                TextField("Email", text: $email).textContentType(.username).autocorrectionDisabled()
                    .disabled(model.busy).accessibilityIdentifier("account-signin-email")
                SecureField("Password", text: $password).textContentType(.password)
                    .disabled(model.busy).accessibilityIdentifier("account-signin-password")

                Button("Sign in") {
                    model.submit(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password,
                                 home: home, onSuccess: onSuccess)
                    password = ""
                }.disabled(model.busy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty).accessibilityIdentifier("account-signin-submit")
            }
            if model.busy { ProgressView(model.appleLoginURL == nil ? "Signing in…" : "Waiting for Apple sign-in…") }
            if let error = model.error { Text(error).foregroundStyle(.orange).accessibilityIdentifier("account-signin-error") }
            Button("Cancel") { close() }
        }
        .frame(maxWidth: 1000).padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .onExitCommand { close() }
        .onDisappear { password = ""; Task { await model.cancel() } }
    }
    private func qrCode(_ url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
    private func close() {
        password = ""
        Task { if await model.cancel() { onClose() } }
    }
}
