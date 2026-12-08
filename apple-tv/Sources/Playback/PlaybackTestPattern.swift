import SwiftUI

/// A silent, static broadcast-style card behind the player's loading status.
struct PlaybackTestPattern: View {
    private let lightGray = Color(white: 0.72)
    private let magenta = Color(red: 1, green: 0, blue: 1)
    private let nearBlack = Color(white: 0.07)

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                bars([lightGray, .yellow, .cyan, .green, magenta, .red, .blue])
                    .frame(height: geometry.size.height * 0.67)
                bars([.blue, nearBlack, magenta, nearBlack, .cyan, nearBlack, lightGray])
                    .frame(height: geometry.size.height * 0.09)
                bars([Color(red: 0.0, green: 0.14, blue: 0.24), .white,
                      Color(red: 0.18, green: 0.0, blue: 0.27), .black, nearBlack, .black, Color(white: 0.18)])
            }
            .brightness(-0.15)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func bars(_ colors: [Color]) -> some View {
        HStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { colors[$0] }
        }
    }
}
