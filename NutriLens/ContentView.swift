import SwiftUI

struct ContentView: View {
    @StateObject private var webState = WebViewState()

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()

            NutriLensWebView(state: webState)
                .ignoresSafeArea()

            if !webState.hasLoadedFirstPage && webState.errorMessage == nil {
                VStack(spacing: 16) {
                    ProgressView()
                        .tint(Color("AccentColor"))
                        .scaleEffect(1.2)
                    Text("NutriLens")
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(.secondary)
                }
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
            }
        }
        .animation(.easeOut(duration: 0.25), value: webState.hasLoadedFirstPage)
    }
}
