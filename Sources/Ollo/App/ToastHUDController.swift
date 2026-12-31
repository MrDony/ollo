// Sources/Ollo/App/ToastHUDController.swift
import AppKit
import SwiftUI

/// Shows a toast in its own small window when the launcher is closed, so
/// captures that happen in the background (for example for an AI client) are
/// still visible. The launcher shows its own toasts while it is open.
@MainActor
final class ToastHUDController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ payload: ToastPayload) {
        hideTask?.cancel()

        let host = NSHostingView(
            rootView: ScreenshotToastView(
                title: payload.title,
                message: payload.message,
                thumbnailUrl: payload.thumbnailUrl,
                type: payload.type,
                onDrag: { [weak self] dragging in
                    if dragging { self?.hideTask?.cancel() } else { self?.hideSoon() }
                }
            )
            // Room for the toast's shadow.
            .padding(24)
        )

        let panel = self.panel ?? makePanel()
        self.panel = panel

        panel.contentView = host
        let size = host.fittingSize
        panel.setContentSize(size)

        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(
                NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height + 12)
            )
        }

        // A toast with a picture can be dragged from; others let clicks through.
        panel.ignoresMouseEvents = payload.thumbnailUrl == nil
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideSoon()
    }

    private func hideSoon() {
        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(nanoseconds: AppConfig.shared.ui.toastShownTime)

            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        return panel
    }
}
