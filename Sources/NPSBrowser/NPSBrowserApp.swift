import SwiftUI
import AppKit
import NPSCore

@main
struct NPSBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup(L10n.tr("app.name")) {
            MainView()
                .environmentObject(appState)
                .frame(minWidth: 960, minHeight: 560)
                .onAppear {
                    appDelegate.appState = appState
                }
                .task {
                    await appState.bootstrap()
                }
        }
        .commands {
            CommandMenu(L10n.tr("menu.database")) {
                Button(L10n.tr("menu.reload")) {
                    Task { await appState.reloadCurrentCatalog() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appState.isLoading)

                Button(L10n.tr("menu.reload_all")) {
                    Task { await appState.reloadAllCatalogs() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(appState.isLoading)

                Button(L10n.tr("menu.open_library")) {
                    appState.openLibraryFolder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button(L10n.tr("bookmarks.export")) {
                    appState.exportBookmarks()
                }
                .disabled(appState.bookmarks.isEmpty)

                Button(L10n.tr("bookmarks.import")) {
                    appState.importBookmarks()
                }

                Divider()

                Button(L10n.tr("menu.check_updates")) {
                    Task { await appState.checkForUpdates(silentIfUpToDate: false) }
                }
            }

            CommandGroup(after: .sidebar) {
                Button(L10n.tr("menu.toggle_details")) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        appState.showInspector.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
            }
        }

        Settings {
            PreferencesView()
                .environmentObject(appState)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private var isTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isTerminating, let downloadService = appState?.downloadService else {
            return .terminateNow
        }

        // Only delay termination if there are active downloads that need resumeData captured
        guard downloadService.activeCount > 0 else {
            return .terminateNow
        }

        isTerminating = true
        Task { @MainActor in
            await downloadService.pauseAllAndPersist()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
