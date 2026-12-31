import SwiftUI

struct ContentView: View {
    @StateObject private var webState = WebViewState()

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()

            NutriLensWebView(state: webState)
                .ignoresSafeArea()

            // Smooth opaque splash overlay that fades cleanly once the app hydrates
            if !webState.hasLoadedFirstPage && webState.errorMessage == nil {
                ZStack {
                    Color("LaunchBackground")
                        .ignoresSafeArea()

                    VStack(spacing: 16) {
                        ProgressView()
                            .tint(Color("AccentColor"))
                            .scaleEffect(1.15)
                        Text("NutriLens")
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(.secondary)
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
                            .foregroundStyle(.white)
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
        .animation(.easeOut(duration: 0.3), value: webState.hasLoadedFirstPage)
        .preferredColorScheme(webState.preferredColorScheme)
    }
}
