import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NPSCore

struct PreferencesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var draft: AppSettingsSnapshot = .makeDefault()
    @State private var validationError: String?

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                generalTab
                    .tabItem {
                        Label(L10n.tr("prefs.tab.general"), systemImage: "gearshape")
                    }

                extractionTab
                    .tabItem {
                        Label(L10n.tr("prefs.tab.extraction"), systemImage: "archivebox")
                    }

                sourcesTab
                    .tabItem {
                        Label(L10n.tr("prefs.tab.sources"), systemImage: "globe")
                    }
            }
            .padding(14)

            if let validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            Divider()

            HStack {
                Button(L10n.tr("prefs.reset_defaults")) {
                    draft = appState.resetSettings()
                    validationError = nil
                }

                Spacer()

                Button(L10n.tr("prefs.cancel")) {
                    draft = appState.settings
                    validationError = nil
                }
                .disabled(draft == appState.settings)

                Button(L10n.tr("prefs.save")) {
                    saveDraft()
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft == appState.settings)
            }
            .padding(12)
        }
        .frame(width: 660, height: 500)
        .onAppear {
            draft = appState.settings
        }
    }

    private var generalTab: some View {
        Form {
            Section {
                HStack {
                    TextField(L10n.tr("prefs.download_folder"), text: $draft.downloadDirectoryPath)
                    Button(L10n.tr("prefs.choose")) {
                        if let path = pickFolder(initialPath: draft.downloadDirectoryPath) {
                            draft.downloadDirectoryPath = path
                        }
                    }
                }

                HStack {
                    TextField(L10n.tr("prefs.extraction_folder"), text: $draft.extractionDirectoryPath)
                    Button(L10n.tr("prefs.choose")) {
                        if let path = pickFolder(initialPath: draft.extractionDirectoryPath) {
                            draft.extractionDirectoryPath = path
                        }
                    }
                    Button(L10n.tr("prefs.same_as_download")) {
                        draft.extractionDirectoryPath = draft.downloadDirectoryPath
                    }
                }

                Stepper(
                    "\(L10n.tr("prefs.concurrent_downloads")): \(draft.maxConcurrentDownloads)",
                    value: $draft.maxConcurrentDownloads,
                    in: 1...10
                )
            }

            Section {
                Toggle(L10n.tr("prefs.hide_invalid"), isOn: $draft.hideInvalidItems)
                Toggle(L10n.tr("prefs.verify_sha256"), isOn: $draft.verifySHA256)
                Toggle(L10n.tr("prefs.pretty_ps3"), isOn: $draft.prettyPS3Filenames)
                Toggle(L10n.tr("prefs.check_updates_launch"), isOn: $draft.checkForUpdatesOnLaunch)
            }
        }
        .formStyle(.grouped)
    }

    private var extractionTab: some View {
        Form {
            Section {
                Toggle(L10n.tr("prefs.extract_after_dl"), isOn: $draft.extractAfterDownloading)

                Group {
                    Toggle(L10n.tr("prefs.keep_pkg"), isOn: $draft.keepPkgAfterExtraction)
                    Toggle(L10n.tr("prefs.save_as_zip"), isOn: $draft.saveAsZip)
                    Toggle(L10n.tr("prefs.create_license"), isOn: $draft.createLicense)
                    Toggle(L10n.tr("prefs.compress_psp"), isOn: $draft.compressPSPISO)

                    Stepper(
                        "\(L10n.tr("prefs.compression_level")): \(draft.pspCompressionFactor)",
                        value: $draft.pspCompressionFactor,
                        in: 1...9
                    )
                    .disabled(!draft.compressPSPISO)
                }
                .disabled(!draft.extractAfterDownloading)
            }
        }
        .formStyle(.grouped)
    }

    private var sourcesTab: some View {
        Form {
            ForEach(ConsoleType.allCases) { console in
                Section(console.displayName) {
                    ForEach(console.supportedCategories) { category in
                        let key = CatalogKey(console: console, category: category)
                        HStack(spacing: 8) {
                            Text(L10n.categoryPlural(category))
                                .frame(width: 96, alignment: .leading)

                            TextField(
                                key.defaultTSVURL.absoluteString,
                                text: Binding(
                                    get: { draft.sourceURLs[key.id] ?? "" },
                                    set: { draft.setSourceURL($0, for: key) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)

                            Button(L10n.tr("prefs.choose")) {
                                if let url = pickFile(allowedExtension: "tsv") {
                                    draft.setSourceURL(url.absoluteString, for: key)
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section(L10n.tr("details.include_cpack")) {
                HStack(spacing: 8) {
                    Text(L10n.tr("prefs.compat_packs"))
                        .frame(width: 140, alignment: .leading)
                    TextField(AppSettingsSnapshot.defaultCompatPackURL, text: $draft.compatPackURL)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.tr("prefs.choose")) {
                        if let url = pickFile(allowedExtension: "txt") {
                            draft.compatPackURL = url.absoluteString
                        }
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 8) {
                    Text(L10n.tr("prefs.compat_patches"))
                        .frame(width: 140, alignment: .leading)
                    TextField(AppSettingsSnapshot.defaultCompatPatchURL, text: $draft.compatPatchURL)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.tr("prefs.choose")) {
                        if let url = pickFile(allowedExtension: "txt") {
                            draft.compatPatchURL = url.absoluteString
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func saveDraft() {
        for key in CatalogKey.allSupported {
            let raw = (draft.sourceURLs[key.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                guard let url = AppSettingsSnapshot.parseLocationURL(raw),
                      url.pathExtension.lowercased() == "tsv" else {
                    validationError = L10n.tr("prefs.invalid_url", "tsv", L10n.catalogShortTitle(key), raw)
                    return
                }
            }
        }
        for (label, raw) in [(L10n.tr("prefs.compat_packs"), draft.compatPackURL), (L10n.tr("prefs.compat_patches"), draft.compatPatchURL)] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                guard let url = AppSettingsSnapshot.parseLocationURL(trimmed),
                      url.pathExtension.lowercased() == "txt" else {
                    validationError = L10n.tr("prefs.invalid_url", "txt", label, trimmed)
                    return
                }
            }
        }

        validationError = nil
        appState.saveSettings(draft)
    }

    private func pickFolder(initialPath: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if !initialPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: (initialPath as NSString).expandingTildeInPath)
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func pickFile(allowedExtension: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let type = UTType(filenameExtension: allowedExtension) {
            panel.allowedContentTypes = [type]
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
