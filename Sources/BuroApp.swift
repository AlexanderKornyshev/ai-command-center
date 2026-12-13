// Modified for the fork: optional shared project metadata.
import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let agents = Agents()
    private var windowObserver: NSObjectProtocol?
    func applicationDidFinishLaunching(_ notification: Notification) {
        ThemeManager.shared.applyAppearance()
        #if !BURO_TEST
        TaskNotifications.shared.configure()
        #endif
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
        if !UserDefaults.standard.bool(forKey:"didPresentSplitDesk") {
            if let window = NSApp.mainWindow, fitSplitWindow(window) { return }
            windowObserver = NotificationCenter.default.addObserver(forName:NSWindow.didBecomeMainNotification,object:nil,queue:.main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let window = note.object as? NSWindow, self.fitSplitWindow(window) else { return }
                    if let observer = self.windowObserver { NotificationCenter.default.removeObserver(observer); self.windowObserver = nil }
                }
            }
        }
    }
    private func fitSplitWindow(_ window: NSWindow) -> Bool {
        guard window.title == "AI - Command Center", let screen = window.screen else { return false }
        if !window.styleMask.contains(.fullScreen) { window.setFrame(screen.visibleFrame,display:true) }
        UserDefaults.standard.set(true,forKey:"didPresentSplitDesk")
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard Self.agents.busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("Завершить активные запуски?")
        alert.informativeText = L("В AI - Command Center ещё работают исполнители.")
        alert.addButton(withTitle:L("Продолжить работу")); alert.addButton(withTitle:L("Остановить и выйти"))
        if alert.runModal() == .alertSecondButtonReturn {
            Self.agents.stopAll()
            Task { @MainActor in
                while Self.agents.busy { try? await Task.sleep(for:.milliseconds(50)) }
                sender.reply(toApplicationShouldTerminate:true)
            }
            return .terminateLater
        }
        return .terminateCancel
    }
}
#if !BURO_TEST
@main
struct BuroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Workspace()
    @ObservedObject private var theme = ThemeManager.shared
    @ObservedObject private var language = LanguageManager.shared
    var body: some Scene {
        Window("AI - Command Center",id:"desk") {
            Desk(store:store,agents:AppDelegate.agents).preferredColorScheme(theme.theme.colorScheme)
                .task {
                    while !Task.isCancelled {
                        SharedDesk.tick(store,AppDelegate.agents)
                        do { try await Task.sleep(for:.seconds(6)) } catch { return }
                    }
                }
                .background { TaskStatusObserver(store:store,agents:AppDelegate.agents) }
                .navigationSubtitle(AppVersion.current?.label ?? "")
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in store.flushDrafts() }
                .buroLanguage(language.language).tint(Color.pine)
                .id(theme.theme)
        }.defaultSize(width:1640,height:900)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button(L("Новая задача")){ NotificationCenter.default.post(name:.init("BuroNew"),object:nil) }.keyboardShortcut("n")
                Button(L("Добавить проект…")){ NotificationCenter.default.post(name:.init("BuroProject"),object:nil) }.keyboardShortcut("n",modifiers:[.command,.shift])
                Button(L("Координатор…")) { NotificationCenter.default.post(name:.init("BuroCoordinator"),object:nil) }
            }
            ReleaseHistoryCommands()
        }
        Window(L("История релизов"),id:ReleaseHistoryCommands.windowID) {
            ReleaseHistoryView().preferredColorScheme(theme.theme.colorScheme)
                .buroLanguage(language.language)
                .id(theme.theme)
        }.defaultSize(width:640,height:590).defaultLaunchBehavior(.suppressed)
            .windowResizability(.contentMinSize).commandsRemoved()
        Settings {
            ProfileSettings(profile:store.profile,store:store).preferredColorScheme(theme.theme.colorScheme)
                .buroLanguage(language.language).tint(Color.pine)
                .id(theme.theme)
        }
    }
}
#endif
