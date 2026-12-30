import SwiftUI
import NPSCore

struct DownloadsView: View {
    @EnvironmentObject private var appState: AppState

    private var activeItems: [DownloadTaskItem] {
        appState.downloadService.items.filter { $0.state.isActive || $0.state == .paused }
    }

    private var finishedItems: [DownloadTaskItem] {
        appState.downloadService.items.filter { item in
            switch item.state {
            case .completed, .failed: return true
            default: return false
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if appState.downloadService.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 44, weight: .light))
                        .foregroundColor(.secondary)
                    Text(L10n.tr("downloads.empty"))
                        .font(.headline)
                    Text(L10n.tr("downloads.empty_subtitle"))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !activeItems.isEmpty {
                            sectionView(title: L10n.tr("downloads.section.active"), items: activeItems)
                        }
                        if !finishedItems.isEmpty {
                            sectionView(title: L10n.tr("downloads.section.finished"), items: finishedItems)
                        }
                    }
                    .padding(18)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("downloads.title"))
                    .font(.headline)
                if appState.totalDownloadSpeed > 0 {
                    let speed = ByteCountFormatter.string(fromByteCount: Int64(appState.totalDownloadSpeed), countStyle: .file)
                    Text("\(speed)/s")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.accentColor)
                } else if let freeBytes = appState.availableDiskSpaceBytes {
                    let formatted = ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)
                    Text(L10n.tr("status.free_space", formatted))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                appState.openLibraryFolder()
            } label: {
                Label(L10n.tr("menu.open_library"), systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(L10n.tr("downloads.clear_finished")) {
                appState.downloadService.clearCompletedAndFailed()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!appState.downloadService.hasRemovableItems)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func sectionView(title: String, items: [DownloadTaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 8) {
                ForEach(items) { item in
                    DownloadCardView(item: item)
                }
            }
        }
    }
}

private struct DownloadCardView: View {
    @EnvironmentObject private var appState: AppState
    let item: DownloadTaskItem

    var body: some View {
        HStack(spacing: 14) {
            ConsoleBadgeIcon(console: item.console)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    SubtleTag(text: L10n.downloadKind(item.kind))

                    Spacer()

                    if item.state == .downloading {
                        Text("\(Int((item.progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundColor(.secondary)
                    }
                }

                ProgressView(value: progressValue)
                    .tint(progressTint)

                Text(statusDescription)
                    .font(.caption)
                    .foregroundColor(statusColor)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                primaryActionButton

                Button {
                    appState.downloadService.remove(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary.opacity(0.7))
                }
                .buttonStyle(.borderless)
                .help(L10n.tr("downloads.action.remove"))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07))
                )
        )
    }

    private var progressValue: Double {
        switch item.state {
        case .completed: return 1.0
        default: return min(max(item.progress, 0), 1)
        }
    }

    private var progressTint: Color {
        switch item.state {
        case .completed: return .green
        case .failed: return .red
        case .paused: return .orange
        default: return .accentColor
        }
    }

    private var statusColor: Color {
        if case .failed = item.state { return .red }
        return .secondary
    }

    private var statusDescription: String {
        switch item.state {
        case .queued:
            return L10n.tr("downloads.status.queued")
        case .downloading:
            var parts: [String] = []
            if item.totalBytes > 0 {
                let done = ByteCountFormatter.string(fromByteCount: item.bytesDownloaded, countStyle: .file)
                let total = ByteCountFormatter.string(fromByteCount: item.totalBytes, countStyle: .file)
                parts.append("\(done) / \(total)")
            }
            if item.bytesPerSecond > 0 {
                let speed = ByteCountFormatter.string(fromByteCount: Int64(item.bytesPerSecond), countStyle: .file)
                parts.append("\(speed)/s")
            }
            if let eta = item.estimatedSecondsRemaining, eta.isFinite && eta > 0 {
                parts.append(Self.formatETA(eta))
            }
            return parts.isEmpty ? L10n.tr("downloads.status.downloading") : parts.joined(separator: " · ")
        case .verifying:
            return L10n.tr("downloads.status.verifying")
        case .extracting:
            return L10n.tr("downloads.status.extracting")
        case .paused:
            return L10n.tr("downloads.status.paused")
        case .completed(let note):
            if let note, !note.isEmpty { return note }
            return L10n.tr("downloads.status.completed")
        case .failed(let message):
            return message
        }
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        if item.state.canPause {
            Button {
                appState.downloadService.pause(id: item.id)
            } label: {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 20))
            }
            .buttonStyle(.borderless)
            .help(L10n.tr("downloads.action.pause"))
        } else if item.state.canResume {
            Button {
                appState.downloadService.resume(id: item.id)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 20))
            }
            .buttonStyle(.borderless)
            .help(L10n.tr("downloads.action.resume"))
        } else if item.state.canReveal {
            Button {
                FileSystemHelper.revealInFinder(path: item.revealedPath ?? item.downloadedFilePath)
            } label: {
                Image(systemName: "folder.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.borderless)
            .help(L10n.tr("downloads.action.reveal"))
        }
    }

    private static func formatETA(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%dh %02dm", h, m) }
        if m > 0 { return String(format: "%dm %02ds", m, s) }
        return "\(s)s"
    }
}
