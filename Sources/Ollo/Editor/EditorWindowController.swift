import AppKit
import ImageIO
import SwiftUI

/// Opens screenshots in their own normal window, apart from the launcher panel.
@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    static let shared = EditorWindowController()

    private var windows: [URL: NSWindow] = [:]
    /// Where focus goes when the last editor window closes.
    var returnTo: NSRunningApplication?

    func open(url: URL) {
        let key = url.standardizedFileURL
        if let existing = windows[key] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            GeneralUtils.generateToast(
                title: "Can't open", message: url.lastPathComponent, type: "error")
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Edit · \(url.lastPathComponent)"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(red: 0.031, green: 0.016, blue: 0.051, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 1000, height: 480)
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: EditorView(
                sourceURL: url, base: image,
                onClose: { [weak self, weak window] in
                    if let window { self?.closeToLibrary(window) }
                },
                onModified: { [weak window] modified in window?.isDocumentEdited = modified }))
        window.center()
        windows[key] = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Leaving from inside the editor goes back to where it was opened from.
    private func closeToLibrary(_ window: NSWindow) {
        let previous = returnTo
        // Nil so that closing does not hand focus away just as the library opens.
        returnTo = nil
        window.close()
        NotificationCenter.default.post(name: .olloReturnToLibrary, object: previous)
        returnTo = previous
    }

    /// The red button (Esc has its own two-press guard in the editor).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender.isDocumentEdited else { return true }
        let dialog = OlloDialog(
            title: "Discard unsaved changes?",
            message: "The original screenshot is not affected.",
            actions: [
                .init(label: "Keep editing", symbol: "pencil"),
                .init(label: "Discard", symbol: "trash", isDestructive: true),
            ],
            cancelIndex: 0)
        dialog.ask(over: sender) { [weak sender] index in
            // close() does not ask again.
            if index == 1 { sender?.close() }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== closing }

        // Without this Ollo stays frontmost with no window, and typing goes nowhere.
        if windows.isEmpty, NSApp.isActive {
            returnTo?.activate()
        }
    }
}
