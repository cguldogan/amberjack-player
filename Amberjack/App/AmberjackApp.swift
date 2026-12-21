import SwiftUI

@main
struct AmberjackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = PlayerModel.shared

    var body: some Scene {
        Window("Amberjack", id: "main") {
            ContentView()
                .environment(model)
                .environment(\.skin, model.skin)
                .preferredColorScheme(model.skin.isDark ? .dark : .light)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            PlayerCommands(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var keyMonitor: Any?
    private var occlusionObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The playlist swallows a bare Space before the menu shortcut sees it,
        // so play/pause is caught here, ahead of whichever view has focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard event.charactersIgnoringModifiers == " ", modifiers.isEmpty,
                  let window = event.window, window.attachedSheet == nil, !(window is NSPanel),
                  !(window.firstResponder is NSText) else { return event }
            PlayerModel.shared.togglePlayPause()
            return nil
        }
        watchWindowVisibility()
    }

    /// Tells the model whether the player window can be seen, so that it
    /// does not animate a spectrum nobody is looking at.
    private func watchWindowVisibility() {
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let windows = NSApp.windows.filter { !($0 is NSPanel) && $0.contentView != nil }
                PlayerModel.shared.isWindowVisible = windows.contains { $0.occlusionState.contains(.visible) }
            }
        }
    }

    /// Files opened from Finder, "Open With", or dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        PlayerModel.shared.add(urls, playFirst: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        PlayerModel.shared.saveNow()
    }
}

struct PlayerCommands: Commands {
    @Bindable var model: PlayerModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Amberjack") { About.show() }
            Divider()
            Button("Make Amberjack the Default Player") { DefaultPlayer.makeDefault() }
        }
        CommandGroup(replacing: .newItem) {
            Button("Add Files or Folders…") { model.openFiles() }
                .keyboardShortcut("o")
        }
        CommandMenu("Playlist") {
            Button("New Playlist…") { model.newPlaylist() }
                .keyboardShortcut("n")
            Button("Rename…") { model.renameActivePlaylist() }
            Button("Delete") { model.deleteActivePlaylist() }
                .disabled(!model.library.canDelete)
            Divider()
            Button("Import Playlist…") { model.importPlaylists() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("Export Playlist…") { model.exportPlaylist() }
                .keyboardShortcut("s")
                .disabled(model.playlist.isEmpty)
            Divider()
            Picker("Order Added Folders By", selection: $model.folderOrder) {
                ForEach(FolderOrder.allCases) { order in
                    Text(order.name).tag(order)
                }
            }
            PlaylistPicker(model: model)
        }
        CommandMenu("Playback") {
            Button(model.state == .playing ? "Pause" : "Play") { model.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Stop") { model.stop() }
                .keyboardShortcut(".")
            Divider()
            Button("Next Track") { model.next() }
                .keyboardShortcut(.rightArrow)
            Button("Previous Track") { model.previous() }
                .keyboardShortcut(.leftArrow)
            Button("Forward 5 Seconds") { model.seek(by: 5) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            Button("Back 5 Seconds") { model.seek(by: -5) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
            Divider()
            Button("Volume Up") { model.adjustVolume(by: 0.05) }
                .keyboardShortcut(.upArrow)
            Button("Volume Down") { model.adjustVolume(by: -0.05) }
                .keyboardShortcut(.downArrow)
            Divider()
            Toggle("Shuffle", isOn: Binding(get: { model.playlist.shuffle }, set: { _ in model.toggleShuffle() }))
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Repeat: \(model.playlist.repeatMode.label)") { model.cycleRepeat() }
                .keyboardShortcut("r")
        }
        CommandGroup(after: .toolbar) {
            Toggle("Equalizer", isOn: $model.showEqualizer)
                .keyboardShortcut("e")
            Toggle("Playlist", isOn: $model.showPlaylist)
                .keyboardShortcut("l")
            Divider()
            Picker("Skin", selection: $model.skinID) {
                ForEach(Skin.all) { skin in
                    Text(skin.name).tag(skin.id)
                }
            }
            Picker("Visualizer", selection: $model.visualizerStyle) {
                ForEach(VisualizerStyle.allCases) { style in
                    Text(style.name).tag(style)
                }
            }
        }
    }
}

extension RepeatMode {
    var label: String {
        switch self {
        case .off: "Off"
        case .all: "All"
        case .one: "One"
        }
    }
}
