import SimpleCore
import SwiftUI

/// Clean geometric artwork rendered natively in SwiftUI for each game's card and hub header.
struct GameArtworkView: View {
    let gameID: GameID
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch gameID {
        case .shift:
            shiftArtwork
        case .drop:
            dropArtwork
        }
    }

    private var shiftArtwork: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.11, green: 0.14, blue: 0.22), Color(red: 0.08, green: 0.09, blue: 0.13)]
                    : [Color(red: 0.91, green: 0.94, blue: 1.00), Color(red: 0.96, green: 0.97, blue: 1.00)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle board silhouette with 4 sculpted blocks
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.75))
                    .frame(width: 148, height: 112)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        sculptedBlock(color: .blue, width: 74, height: 36)
                        sculptedBlock(color: .orange, width: 38, height: 36)
                    }
                    HStack(spacing: 8) {
                        sculptedBlock(color: .mint, width: 38, height: 36)
                        sculptedBlock(color: Color(red: 0.95, green: 0.28, blue: 0.25), width: 74, height: 36)
                    }
                }

                // Minimalist colored gate pills on the frame
                Capsule()
                    .fill(Color.blue)
                    .frame(width: 44, height: 5)
                    .offset(x: -22, y: -59)

                Capsule()
                    .fill(Color(red: 0.95, green: 0.28, blue: 0.25))
                    .frame(width: 44, height: 5)
                    .offset(x: 22, y: 59)
            }
            .offset(x: 52, y: 4)
        }
    }

    private var dropArtwork: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.14, green: 0.12, blue: 0.24), Color(red: 0.07, green: 0.08, blue: 0.12)]
                    : [Color(red: 0.93, green: 0.92, blue: 1.00), Color(red: 0.97, green: 0.96, blue: 1.00)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            ZStack {
                // Soft concentric depth ring + dark bottomless hole
                Circle()
                    .strokeBorder(
                        Color.indigo.opacity(colorScheme == .dark ? 0.55 : 0.35),
                        lineWidth: 6
                    )
                    .frame(width: 96, height: 96)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.black, Color(red: 0.08, green: 0.08, blue: 0.13)],
                            center: .center,
                            startRadius: 8,
                            endRadius: 46
                        )
                    )
                    .frame(width: 84, height: 84)

                // Minimalist 3D-lite geometric shapes orbiting/tipping toward the hole
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(red: 0.95, green: 0.29, blue: 0.26).gradient)
                    .frame(width: 28, height: 28)
                    .rotationEffect(.degrees(-18))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
                    .offset(x: -54, y: -28)

                Circle()
                    .fill(Color.mint.gradient)
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                    .offset(x: 48, y: -34)

                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.orange.gradient)
                    .frame(width: 24, height: 34)
                    .rotationEffect(.degrees(16))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
                    .offset(x: 56, y: 24)

                Circle()
                    .fill(Color.blue.gradient)
                    .frame(width: 16, height: 16)
                    .offset(x: -36, y: 36)
            }
            .offset(x: 58, y: 4)
        }
    }

    private func sculptedBlock(color: Color, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(color.gradient)
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
            )
            .shadow(color: color.opacity(0.28), radius: 5, y: 3)
    }
}
