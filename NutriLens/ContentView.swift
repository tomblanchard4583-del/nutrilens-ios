import SwiftUI

private struct NutriLensApertureMark: View {
    var size: CGFloat = 76

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(Color(red: 20/255, green: 20/255, blue: 23/255))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.24), radius: 14, y: 8)

            Circle()
                .trim(from: 0.0, to: 0.75)
                .stroke(
                    Color(red: 200/255, green: 242/255, blue: 79/255),
                    style: StrokeStyle(lineWidth: size * 0.105, lineCap: .round)
                )
                .rotationEffect(.degrees(180))
                .frame(width: size * 0.5, height: size * 0.5)

            Circle()
                .fill(Color(red: 248/255, green: 246/255, blue: 240/255))
                .frame(width: size * 0.225, height: size * 0.225)

            Circle()
                .fill(Color(red: 242/255, green: 84/255, blue: 45/255))
                .frame(width: size * 0.135, height: size * 0.135)
                .offset(x: -size * 0.18, y: size * 0.18)
        }
        .frame(width: size, height: size)
    }
}

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var webState = WebViewState()

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()

            NutriLensWebView(state: webState)
                .ignoresSafeArea()

            // Smooth VIVE splash overlay that fades cleanly once the web app hydrates
            if !webState.hasLoadedFirstPage && webState.errorMessage == nil {
                ZStack {
                    Color("LaunchBackground")
                        .ignoresSafeArea()

                    VStack(spacing: 14) {
                        NutriLensApertureMark(size: 76)
                        Text("NutriLens")
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(.primary)
                    }
                }
                .zIndex(1)
                .transition(.opacity)
            }

            if let errorMessage = webState.errorMessage, !webState.hasLoadedFirstPage {
                VStack(spacing: 16) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 40))
                        .foregroundStyle(Color("AccentColor"))

                    Text("Connexion impossible")
                        .font(.title3.bold())

                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Button(action: {
                        webState.reload()
                    }) {
                        Text("Réessayer")
                            .font(.headline)
                            .foregroundStyle(colorScheme == .dark ? Color(red: 20/255, green: 20/255, blue: 23/255) : .white)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 12)
                            .background(Color("AccentColor"))
                            .clipShape(Capsule())
                    }
                    .padding(.top, 4)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color("LaunchBackground").ignoresSafeArea())
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.28), value: webState.hasLoadedFirstPage)
        .preferredColorScheme(webState.preferredColorScheme)
    }
}
