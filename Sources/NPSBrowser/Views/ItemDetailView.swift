import SwiftUI
import AppKit
import NPSCore

struct ItemDetailView: View {
    @EnvironmentObject private var appState: AppState

    @State private var artworkImage: NSImage?
    @State private var isLoadingArtwork = false
    @State private var copiedField: String?

    var body: some View {
        Group {
            if let item = appState.primarySelectedItem {
                singleItemContent(item)
            } else if appState.destination != .downloads && appState.selectedItems.count > 1 {
                multiSelectionContent(appState.selectedItems)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(.secondary)
                    Text(L10n.tr("details.none_selected"))
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func singleItemContent(_ item: CatalogItem) -> some View {
        let dlcs = appState.relatedDLCs(for: item)
        let activeDownload = appState.downloadItem(for: item)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                artworkHero(for: item)
                    .task(id: item.id) {
                        artworkImage = nil
                        isLoadingArtwork = true
                        let fetched = await appState.artworkService.fetchImage(for: item)
                        if !Task.isCancelled {
                            artworkImage = fetched
                            isLoadingArtwork = false
                        }
                    }

                VStack(alignment: .leading, spacing: 16) {
                    // Header block
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name)
                                .font(.title3.weight(.bold))
                                .textSelection(.enabled)

                            if let original = item.originalName, !original.isEmpty, original != item.name {
                                Text(original)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .textSelection(.enabled)
                            }

                            HStack(spacing: 6) {
                                SubtleTag(text: item.console.displayName, tint: ThemeStyle.color(for: item.console))
                                SubtleTag(text: item.region)
                                SubtleTag(text: L10n.categorySingular(item.category))
                            }
                            .padding(.top, 2)
                        }

                        Spacer(minLength: 4)

                        Button {
                            appState.toggleBookmark(for: item)
                        } label: {
                            Image(systemName: appState.isBookmarked(item) ? "star.fill" : "star")
                                .foregroundColor(appState.isBookmarked(item) ? .yellow : .secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .disabled(item.directDownloadURL == nil)
                        .help(appState.isBookmarked(item) ? L10n.tr("details.bookmark_remove") : L10n.tr("details.bookmark_add"))
                    }

                    // Primary Action (Download / Live Progress / Show in Finder)
                    primaryActionCard(for: item, activeDownload: activeDownload)

                    // Extras & Companion Actions (Updates, Compat Pack, DLCs, RAP/zRIF)
                    extrasSection(for: item, relatedDLCs: dlcs)

                    // Metadata card
                    VStack(alignment: .leading, spacing: 9) {
                        Text(L10n.tr("details.info_section"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                            .textCase(.uppercase)

                        VStack(alignment: .leading, spacing: 8) {
                            infoRow(L10n.tr("details.title_id"), item.titleId, monospaced: true, copyValue: item.titleId)
                            if !item.contentId.isEmpty {
                                infoRow(L10n.tr("details.content_id"), item.contentId, monospaced: true, copyValue: item.contentId)
                            }
                            if let fw = item.requiredFw, !fw.isEmpty {
                                infoRow(L10n.tr("details.required_fw"), item.formattedRequiredFw)
                            }
                            if let ver = item.appVersion, !ver.isEmpty {
                                infoRow(L10n.tr("details.app_version"), ver)
                            }
                            infoRow(L10n.tr("details.file_size"), item.formattedFileSize)
                            infoRow(
                                L10n.tr("details.sha256"),
                                (item.sha256?.count == 64) ? L10n.tr("details.sha256_available") : L10n.tr("details.sha256_none")
                            )
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 20)
            }
        }
        .ignoresSafeArea(edges: .top)
        .onChange(of: item.id) {
            copiedField = nil
        }
    }

    @ViewBuilder
    private func primaryActionCard(for item: CatalogItem, activeDownload: DownloadTaskItem?) -> some View {
        if let dl = activeDownload, dl.state.isActive {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(dl.state == .extracting ? L10n.tr("downloads.status.extracting") : L10n.tr("downloads.status.downloading"))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(Int((dl.progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                    Button {
                        appState.downloadService.pause(id: dl.id)
                    } label: {
                        Image(systemName: "pause.circle.fill")
                    }
                    .buttonStyle(.borderless)
                }
                ProgressView(value: min(max(dl.progress, 0), 1))
                    .tint(.accentColor)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.opacity(0.10))
            )
        } else if let dl = activeDownload, case .completed = dl.state {
            HStack(spacing: 8) {
                Button {
                    FileSystemHelper.revealInFinder(path: dl.revealedPath ?? dl.downloadedFilePath)
                } label: {
                    Label(L10n.tr("downloads.action.reveal"), systemImage: "folder.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)

                Button {
                    appState.requestDownloads(
                        for: [item],
                        includeBase: true,
                        includeUpdate: false,
                        includeCompatPack: false,
                        includeRAP: item.validRAPURL != nil
                    )
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help(L10n.tr("details.download"))
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                let sizeSuffix = item.fileSize != nil ? " · \(item.formattedFileSize)" : ""
                let rapHint = item.validRAPURL != nil ? " + RAP" : ""

                Button {
                    appState.requestDownloads(
                        for: [item],
                        includeBase: true,
                        includeUpdate: false,
                        includeCompatPack: false,
                        includeRAP: item.validRAPURL != nil
                    )
                } label: {
                    Label("\(L10n.tr("details.download"))\(rapHint)\(sizeSuffix)", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(item.directDownloadURL == nil)

                if item.directDownloadURL == nil {
                    Label(L10n.tr("details.missing_link"), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private func extrasSection(for item: CatalogItem, relatedDLCs: [CatalogItem]) -> some View {
        let supportsUpdates = item.category == .games && (item.console == .psv || item.console == .ps3)
        let hasCompat = item.console == .psv && item.category == .games && appState.hasCompatPack(for: item.titleId)
        let hasDLCs = !relatedDLCs.isEmpty
        let hasZRIF = item.hasValidZRIF && item.zrif != nil
        let hasRAP = item.validRAPURL != nil && item.rap != nil

        if supportsUpdates || hasCompat || hasDLCs || hasZRIF || hasRAP {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.tr("details.extras_section"))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)

                VStack(spacing: 6) {
                    if supportsUpdates {
                        extraActionRow(
                            icon: "arrow.down.app",
                            title: item.console == .psv ? L10n.tr("details.include_update") : L10n.tr("details.include_updates"),
                            buttonTitle: L10n.tr("details.download")
                        ) {
                            appState.enqueueDownloads(
                                for: [item],
                                includeBase: false,
                                includeUpdate: true,
                                includeCompatPack: false,
                                includeRAP: false
                            )
                        }
                    }

                    if hasCompat {
                        extraActionRow(
                            icon: "wrench.and.screwdriver",
                            title: L10n.tr("details.include_cpack"),
                            buttonTitle: L10n.tr("details.download")
                        ) {
                            appState.enqueueDownloads(
                                for: [item],
                                includeBase: false,
                                includeUpdate: false,
                                includeCompatPack: true,
                                includeRAP: false
                            )
                        }
                    }

                    if hasDLCs {
                        extraActionRow(
                            icon: "puzzlepiece.extension",
                            title: "\(L10n.tr("details.related_dlcs")) (\(relatedDLCs.count))",
                            buttonTitle: L10n.tr("details.download_all_short")
                        ) {
                            appState.downloadAllRelatedDLCs(for: item)
                        }
                    }

                    if hasZRIF, let zrif = item.zrif {
                        extraActionRow(
                            icon: "key",
                            title: "zRIF",
                            buttonTitle: copiedField == "zrif" ? L10n.tr("details.copied") : L10n.tr("details.copy_short")
                        ) {
                            copyValue(zrif, field: "zrif")
                        }
                    }

                    if hasRAP, let rap = item.rap {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 16)
                            Text(L10n.tr("details.include_rap"))
                                .font(.callout)
                            Spacer()
                            Button(copiedField == "rap" ? L10n.tr("details.copied") : L10n.tr("details.copy_short")) {
                                copyValue(rap, field: "rap")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button(".rap") {
                                appState.enqueueDownloads(
                                    for: [item],
                                    includeBase: false,
                                    includeUpdate: false,
                                    includeCompatPack: false,
                                    includeRAP: true
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                    }
                }
            }
        }
    }

    private func extraActionRow(icon: String, title: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 16)
            Text(title)
                .font(.callout)
                .lineLimit(1)
            Spacer()
            Button(buttonTitle, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func multiSelectionContent(_ items: [CatalogItem]) -> some View {
        let validCount = items.filter { $0.directDownloadURL != nil }.count
        let totalSize: Int64 = items.compactMap(\.fileSize).reduce(0, +)

        return VStack(spacing: 14) {
            Spacer()
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.accentColor)

            Text(L10n.tr("details.multi_selected", items.count))
                .font(.title3.weight(.semibold))

            if totalSize > 0 {
                Text(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))
                    .font(.callout.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            Text(L10n.tr("details.multi_hint"))
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)

            Button {
                appState.requestDownloads(
                    for: items,
                    includeBase: true,
                    includeUpdate: false,
                    includeCompatPack: false,
                    includeRAP: items.contains { $0.validRAPURL != nil }
                )
            } label: {
                Label(L10n.tr("details.download_selected", validCount), systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(validCount == 0)
            .padding(.top, 6)

            Spacer()
        }
        .padding(22)
    }

    private func artworkHero(for item: CatalogItem) -> some View {
        let consoleTint = ThemeStyle.color(for: item.console)

        return ZStack(alignment: .bottom) {
            if let image = artworkImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 236)
                    .blur(radius: 36)
                    .opacity(0.42)
                    .clipped()
                    .mask(
                        LinearGradient(
                            colors: [.black, .black.opacity(0.55), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                LinearGradient(
                    colors: [consoleTint.opacity(0.22), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 236)
            }

            ZStack {
                if let image = artworkImage {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 174, maxHeight: 174)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(0.40), radius: 16, y: 8)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [consoleTint.opacity(0.32), consoleTint.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 160, height: 160)
                        .overlay(
                            Image(systemName: ThemeStyle.icon(for: item.category))
                                .font(.system(size: 44, weight: .light))
                                .foregroundColor(consoleTint.opacity(0.85))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                        )
                }

                if isLoadingArtwork && artworkImage == nil {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.top, 48)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func infoRow(_ label: String, _ value: String, monospaced: Bool = false, copyValue textToCopy: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 72, alignment: .leading)

            Text(value)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer(minLength: 4)

            if let textToCopy {
                Button {
                    copyValue(textToCopy, field: label)
                } label: {
                    Image(systemName: copiedField == label ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                        .foregroundColor(copiedField == label ? .green : .secondary)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func copyValue(_ text: String, field: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        copiedField = field
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedField == field {
                copiedField = nil
            }
        }
    }
}
