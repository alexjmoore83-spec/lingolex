import SwiftUI
import AppKit
import CoreText
import UniformTypeIdentifiers
import Combine

// MARK: - Root view

struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var dropTarget = false

    private var th: Theme { Theme(dark: model.themeDark) }

    var body: some View {
        ZStack {
            AuroraBackground(th: th)

            VStack(spacing: 0) {
                TopBar(model: model, th: th)
                GeometryReader { geo in
                    let w = geo.size.width
                    let leftW = min(430, max(372, w * 0.335))
                    HStack(alignment: .top, spacing: 22) {
                        ControlPanel(model: model, th: th, compact: geo.size.height < 770)
                            .frame(width: leftW, height: geo.size.height)
                        TranscriptPanel(model: model, th: th, dropTarget: $dropTarget)
                            .frame(width: max(0, w - leftW - 22), height: geo.size.height)
                    }
                }
                .frame(maxHeight: .infinity)
                SiteFoot(model: model, th: th)
            }
            .frame(maxWidth: 1400)
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if model.langModalOpen {
                LanguageModal(model: model, th: th)
                    .zIndex(10)
            }
            if model.historyOpen {
                HistoryDrawer(model: model, th: th)
                    .zIndex(11)
            }
            if model.showHelp {
                HelpModal(th: th) { model.showHelp = false }
                    .zIndex(12)
            }
            if let toast = model.toast {
                VStack {
                    Spacer()
                    ToastView(toast: toast, th: th) { model.dismissToast() }
                        .padding(.bottom, 44)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowConfigurator(dark: model.themeDark))
        .preferredColorScheme(model.themeDark ? .dark : .light)
        .animation(.easeOut(duration: 0.2), value: model.langModalOpen)
        .animation(.easeOut(duration: 0.22), value: model.historyOpen)
        .animation(.easeOut(duration: 0.2), value: model.showHelp)
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: model.toast)
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: { $0.isFileURL }) else { return false }
            model.handleFileURL(u)
            return true
        } isTargeted: { on in
            if on != dropTarget { dropTarget = on }
        }
        .onAppear {
            model.start()
            model.installKeyMonitor()
        }
    }
}

// MARK: - Keyboard monitor (Space toggles the microphone when you are not typing)

extension AppModel {
    func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            guard ev.keyCode == 49, !ev.isARepeat,
                  ev.modifierFlags.intersection([.command, .option, .control, .function]).isEmpty else { return ev }
            if self.langModalOpen || self.historyOpen || self.showHelp { return ev }
            if NSApp.keyWindow?.attachedSheet != nil { return ev }
            if let fr = NSApp.keyWindow?.firstResponder, fr is NSText { return ev }
            if self.booted && (self.recording || (!self.busy && !self.starting && !self.finishing)) {
                self.toggleRecord()
                return nil
            }
            return ev
        }
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var pendingURL: URL?
    private var bootSink: AnyCancellable?

    func applicationWillFinishLaunching(_ notification: Notification) {
        registerFonts()
        NSApp.setActivationPolicy(.regular)
        bootSink = model.$booted
            .filter { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let url = self.pendingURL else { return }
                self.pendingURL = nil
                self.model.handleFileURL(url)
            }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        model.start()
        DispatchQueue.main.async {
            for w in NSApp.windows where w.canBecomeMain {
                w.makeKeyAndOrderFront(nil)
            }
            Automation.runIfNeeded(model: self.model)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let u = urls.first(where: { $0.isFileURL }) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.model.booted { self.model.handleFileURL(u) } else { self.pendingURL = u }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for w in NSApp.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil) }
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        model.persistOnQuit()
    }

    /// Register the bundled TTFs with CoreText so the custom Manrope / Instrument Serif / JetBrains Mono faces resolve.
    private func registerFonts() {
        let res = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dir = res.appendingPathComponent("Fonts", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension.lowercased() == "ttf" || f.pathExtension.lowercased() == "otf" {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
    }
}

// MARK: - Menus

struct LingolexCommands: Commands {
    @ObservedObject var model: AppModel

    private var canRecord: Bool { model.booted && !model.busy && !model.finishing && !model.starting }
    private var canPickLang: Bool { model.booted && !model.busy && !model.finishing && !model.starting }
    private var canEdit: Bool { model.editing || (model.hasContent() && !model.recording && !model.busy && !model.finishing && !model.starting) }
    private var canClear: Bool { model.booted && !model.busy && !model.starting }
    private var canCopy: Bool { model.hasContent() && !model.recording }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Audio File…") { model.openFilePanel() }
                .keyboardShortcut("o", modifiers: .command)
            Divider()
            Button(model.recording ? "Stop Recording" : "Start Recording") { model.toggleRecord() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!(canRecord || model.recording))
            Button("Choose Language…") { model.langModalOpen = true }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!canPickLang)
            Button("Transcript Library…") { model.historyOpen = true }
                .keyboardShortcut("h", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save as Plain Text…") { model.exportTranscript(format: "txt") }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.hasContent())
            Button("Save as Markdown…") { model.exportTranscript(format: "md") }
                .disabled(!model.hasContent())
            Button("Save as Subtitles (SRT)…") { model.exportTranscript(format: "srt") }
                .disabled(!model.hasContent())
            Button("Save as WebVTT…") { model.exportTranscript(format: "vtt") }
                .disabled(!model.hasContent())
            Button("Save as JSON + Timings…") { model.exportTranscript(format: "json") }
                .disabled(!model.hasContent())
            Divider()
            Button("Save Recording Audio (WAV)…") { model.saveWavFile() }
                .disabled(!model.canSaveWav)
        }
        CommandGroup(replacing: .pasteboard) {
            Button("Copy Transcript") { model.copyTranscript() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!canCopy)
            Divider()
            Button("Cut") { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }
                .keyboardShortcut("x", modifiers: .command)
            Button("Copy") { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
                .keyboardShortcut("c", modifiers: .command)
            Button("Paste") { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
                .keyboardShortcut("v", modifiers: .command)
            Button("Select All") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
                .keyboardShortcut("a", modifiers: .command)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button(model.editing ? "Finish Editing" : "Edit Transcript") {
                if model.editing { model.exitEdit() } else { model.enterEdit() }
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(!canEdit)
            Button("Clear Transcript") { model.clearTranscript() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!canClear)
        }
        CommandGroup(replacing: .help) {
            Button("Lingolex Help") { model.showHelp = true }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}

// MARK: - Entry point

@main
struct LingolexApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("Lingolex", id: "main") {
            RootView(model: delegate.model)
                .frame(minWidth: 1180, minHeight: 840)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 900)
        .commands { LingolexCommands(model: delegate.model) }
    }
}
