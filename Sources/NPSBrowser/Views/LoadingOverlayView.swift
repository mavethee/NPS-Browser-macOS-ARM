import SwiftUI

struct LoadingOverlayView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)

                Text(appState.loadingMessage)
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .frame(minWidth: 220)

                Button(L10n.tr("alert.loading_cancel")) {
                    appState.cancelLoading()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.regularMaterial)
                    .shadow(radius: 12)
            )
        }
    }
}
