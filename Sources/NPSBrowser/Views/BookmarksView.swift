import SwiftUI
import NPSCore

struct BookmarksView: View {
    @EnvironmentObject private var appState: AppState
    @State private var sortMode: SortMode = .date

    private enum SortMode: String, CaseIterable, Identifiable {
        case date
        case name
        case console

        var id: String { rawValue }
    }

    private var visibleBookmarks: [BookmarkItem] {
        let query = appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = appState.bookmarks.filter { bm in
            guard !query.isEmpty else { return true }
            return bm.name.localizedCaseInsensitiveContains(query)
                || bm.titleId.localizedCaseInsensitiveContains(query)
                || bm.console.rawValue.localizedCaseInsensitiveContains(query)
        }

        switch sortMode {
        case .date:
            return filtered.sorted { $0.dateAdded > $1.dateAdded }
        case .name:
            return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .console:
            return filtered.sorted {
                if $0.console == $1.console {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return $0.console.rawValue < $1.console.rawValue
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: $sortMode) {
                    Text(L10n.tr("bookmarks.sort.date")).tag(SortMode.date)
                    Text(L10n.tr("bookmarks.sort.name")).tag(SortMode.name)
                    Text(L10n.tr("bookmarks.sort.console")).tag(SortMode.console)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 260)

                Spacer()

                Button {
                    appState.importBookmarks()
                } label: {
                    Label(L10n.tr("bookmarks.import_short"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    appState.exportBookmarks()
                } label: {
                    Label(L10n.tr("bookmarks.export_short"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.bookmarks.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)

            Divider()

            if visibleBookmarks.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "star")
                        .font(.system(size: 42, weight: .light))
                        .foregroundColor(.secondary)
                    Text(L10n.tr("bookmarks.empty"))
                        .font(.headline)
                    Text(L10n.tr("bookmarks.empty_subtitle"))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $appState.selectedBookmarkID) {
                    ForEach(visibleBookmarks) { bookmark in
                        let catalogItem = bookmark.asCatalogItem
                        HStack(spacing: 12) {
                            ArtworkThumbnailView(item: catalogItem, size: 42, cornerRadius: 8)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(bookmark.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                HStack(spacing: 6) {
                                    SubtleTag(
                                        text: "\(bookmark.console.rawValue) · \(L10n.categorySingular(bookmark.category))",
                                        tint: ThemeStyle.color(for: bookmark.console)
                                    )
                                    Text(bookmark.titleId)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(.secondary)
                                    Text("·")
                                        .foregroundColor(.secondary.opacity(0.6))
                                    Text(bookmark.region)
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                            }

                            Spacer()

                            Text(catalogItem.formattedFileSize)
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundColor(.secondary)

                            Button {
                                appState.requestDownloads(
                                    for: [catalogItem],
                                    includeBase: true,
                                    includeUpdate: false,
                                    includeCompatPack: false,
                                    includeRAP: catalogItem.validRAPURL != nil
                                )
                            } label: {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 17))
                                    .foregroundColor(.accentColor)
                            }
                            .buttonStyle(.borderless)
                            .help(L10n.tr("details.download"))

                            Button {
                                appState.removeBookmark(id: bookmark.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help(L10n.tr("details.bookmark_remove"))
                        }
                        .padding(.vertical, 5)
                        .tag(bookmark.id)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .onAppear {
            if appState.selectedBookmarkID == nil {
                appState.selectedBookmarkID = visibleBookmarks.first?.id
            }
        }
    }
}
