// Sources/Ollo/App/OlloPanel.swift
import AppKit

@MainActor
final class OlloPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }
}
