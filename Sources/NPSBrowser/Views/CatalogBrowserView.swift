import SwiftUI
import AppKit
import NPSCore

struct CatalogBrowserView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            controlHeader
            Divider()
            contentBody
        }
        .overlay {
            if appState.isLoading {
                LoadingOverlayView()
            }
        }
    }

    private var controlHeader: some View {
        HStack(spacing: 12) {
            // Category pills for the active console
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(appState.activeConsole.supportedCategories) { category in
                        let key = CatalogKey(console: appState.activeConsole, category: category)
                        let isSelected = appState.selectedCatalog.category == category
                        let count = appState.catalogCounts[key] ?? 0
                        categoryPill(category: category, count: count, isSelected: isSelected)
                    }
                }
            }

            Spacer(minLength: 8)

            // Region selector
            Menu {
                ForEach(RegionFilter.allCases) { region in
                    Button {
                        appState.selectedRegion = region
                    } label: {
                        HStack {
                            Text(L10n.regionTitle(region))
                            if appState.selectedRegion == region {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Label(L10n.regionTitle(appState.selectedRegion), systemImage: "globe")
                    .font(.caption.weight(.medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Sort selector
            Menu {
                ForEach(CatalogSortField.allCases) { field in
                    Button {
                        if appState.sortField == field {
                            appState.sortAscending.toggle()
                        } else {
                            appState.sortField = field
                            appState.sortAscending = (field == .name || field == .titleId)
                        }
                    } label: {
                        HStack {
                            Text(L10n.sortFieldTitle(field))
                            if appState.sortField == field {
                                Image(systemName: appState.sortAscending ? "chevron.up" : "chevron.down")
                            }
                        }
                    }
                }
            } label: {
                Label(L10n.sortFieldTitle(appState.sortField), systemImage: "arrow.up.arrow.down")
                    .font(.caption.weight(.medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // View mode switch (List / Cover Grid)
            Picker("", selection: $appState.viewMode) {
                Image(systemName: "list.bullet").tag(CatalogViewMode.list)
                Image(systemName: "square.grid.2x2").tag(CatalogViewMode.grid)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 66)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
    }

    private func categoryPill(category: ContentCategory, count: Int, isSelected: Bool) -> some View {
        let accent = ThemeStyle.color(for: appState.activeConsole)
        return Button {
            Task { await appState.selectCategory(category) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: ThemeStyle.icon(for: category))
                    .font(.system(size: 11, weight: .semibold))
                Text(L10n.categoryPlural(category))
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                }
            }
            .foregroundColor(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? accent : Color.primary.opacity(0.07))
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var contentBody: some View {
        if appState.filteredItems.isEmpty && !appState.isLoading {
            VStack(spacing: 10) {
                Image(systemName: "tray")
                    .font(.system(size: 38, weight: .light))
                    .foregroundColor(.secondary)
                Text(L10n.tr("catalog.empty_title"))
                    .font(.headline)
                Text(L10n.tr("catalog.empty_subtitle"))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if appState.viewMode == .list {
            listView
        } else {
            gridView
        }
    }

    private var listView: some View {
        List(selection: $appState.selectedItemIDs) {
            ForEach(appState.filteredItems) { item in
                CatalogListRow(item: item)
                    .tag(item.id)
                    .contextMenu { itemContextMenu(for: item) }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
    }

    private var gridView: some View {
        let columns = [GridItem(.adaptive(minimum: 154, maximum: 184), spacing: 14)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(appState.filteredItems) { item in
                    CatalogGridCard(
                        item: item,
                        isSelected: appState.selectedItemIDs.contains(item.id)
                    )
                    .onTapGesture {
                        appState.selectedItemIDs = [item.id]
                        if !appState.showInspector {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                appState.showInspector = true
                            }
                        }
                    }
                    .contextMenu { itemContextMenu(for: item) }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func itemContextMenu(for item: CatalogItem) -> some View {
        let targets: [CatalogItem] = appState.selectedItemIDs.contains(item.id) && appState.selectedItems.count > 1
            ? appState.selectedItems
            : [item]

        Button(targets.count > 1 ? L10n.tr("details.download_selected", targets.count) : L10n.tr("details.download")) {
            appState.requestDownloads(
                for: targets,
                includeBase: true,
                includeUpdate: false,
                includeCompatPack: false,
                includeRAP: targets.contains { $0.validRAPURL != nil }
            )
        }

        if targets.count == 1 {
            let dlcs = appState.relatedDLCs(for: item)
            if !dlcs.isEmpty {
                Button(L10n.tr("details.download_all_dlcs", dlcs.count)) {
                    appState.downloadAllRelatedDLCs(for: item)
                }
            }
            Button(appState.isBookmarked(item) ? L10n.tr("details.bookmark_remove") : L10n.tr("details.bookmark_add")) {
                appState.toggleBookmark(for: item)
            }
            Divider()
            Button(L10n.tr("details.copy_title_id")) { copyToPasteboard(item.titleId) }
            if !item.contentId.isEmpty {
                Button(L10n.tr("details.copy_content_id")) { copyToPasteboard(item.contentId) }
            }
            if item.hasValidZRIF, let zrif = item.zrif {
                Button(L10n.tr("details.copy_zrif")) { copyToPasteboard(zrif) }
            }
            if item.validRAPURL != nil, let rap = item.rap {
                Button(L10n.tr("details.copy_rap")) { copyToPasteboard(rap) }
            }
            if let url = item.directDownloadURL {
                Button(L10n.tr("details.copy_url")) { copyToPasteboard(url.absoluteString) }
            }
        }
    }

    private func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}

private struct CatalogListRow: View {
    @EnvironmentObject private var appState: AppState
    let item: CatalogItem
    @State private var isHovering = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        let dlItem = appState.downloadItem(for: item)
        let bookmarked = appState.isBookmarked(item)

        HStack(spacing: 12) {
            ArtworkThumbnailView(item: item, size: 42, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let subType = item.subType, !subType.isEmpty, subType != "PSP" {
                        SubtleTag(text: subType)
                    }
                    if let ver = item.appVersion, !ver.isEmpty, item.category == .updates {
                        SubtleTag(text: "v\(ver)")
                    }
                }

                HStack(spacing: 6) {
                    Text(item.titleId)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)

                    Text("·")
                        .foregroundColor(.secondary.opacity(0.6))

                    Text(item.region)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)

                    if let date = item.lastModificationDate {
                        Text("·")
                            .foregroundColor(.secondary.opacity(0.6))
                        Text(Self.dateFormatter.string(from: date))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    if let fw = item.requiredFw, !fw.isEmpty {
                        Text("·")
                            .foregroundColor(.secondary.opacity(0.6))
                        Text("FW \(item.formattedRequiredFw)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            if let dlItem {
                statusBadge(for: dlItem.state)
            }

            Text(item.formattedFileSize)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundColor(item.fileSize == nil ? .secondary : .primary)
                .frame(minWidth: 70, alignment: .trailing)

            HStack(spacing: 6) {
                Button {
                    appState.toggleBookmark(for: item)
                } label: {
                    Image(systemName: bookmarked ? "star.fill" : "star")
                        .font(.system(size: 13))
                        .foregroundColor(bookmarked ? .yellow : .secondary)
                }
                .buttonStyle(.borderless)
                .opacity(bookmarked || isHovering ? 1 : 0.25)

                Button {
                    appState.requestDownloads(
                        for: [item],
                        includeBase: true,
                        includeUpdate: false,
                        includeCompatPack: false,
                        includeRAP: item.validRAPURL != nil
                    )
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.borderless)
                .disabled(item.directDownloadURL == nil)
                .opacity(isHovering ? 1 : 0.45)
            }
            .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
    }

    @ViewBuilder
    private func statusBadge(for state: DownloadState) -> some View {
        switch state {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundColor(.green)
        case .queued, .downloading, .verifying, .extracting:
            ProgressView()
                .controlSize(.mini)
        case .paused:
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 13))
                .foregroundColor(.orange)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 13))
                .foregroundColor(.red)
        }
    }
}

private struct CatalogGridCard: View {
    @EnvironmentObject private var appState: AppState
    let item: CatalogItem
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        let bookmarked = appState.isBookmarked(item)

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ArtworkThumbnailView(item: item, size: 152, cornerRadius: 12)
                    .shadow(color: .black.opacity(isHovering ? 0.34 : 0.20), radius: isHovering ? 10 : 6, y: 4)

                if bookmarked {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                        .padding(5)
                        .background(Circle().fill(.ultraThinMaterial))
                        .padding(6)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(2)
                    .frame(height: 32, alignment: .topLeading)

                HStack {
                    SubtleTag(text: item.region)
                    Spacer()
                    Text(item.formattedFileSize)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovering ? Color.primary.opacity(0.05) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
