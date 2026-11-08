// Sources/Ollo/Models/CaptureAction.swift
import Foundation

enum CaptureAction: String, CaseIterable, Identifiable {
    case window
    case currentScreen
    case otherDisplays
    case region

    var id: Self { self }

    var title: String {
        switch self {
        case .window: "Window"
        case .currentScreen: "This screen"
        case .otherDisplays: "Other displays"
        case .region: "Select region"
        }
    }

    var subtitle: String {
        switch self {
        case .window: "Choose an open window"
        case .currentScreen: "Capture this screen"
        case .otherDisplays: "Choose from displays"
        case .region: "Drag to select an area"
        }
    }

    var symbol: String {
        switch self {
        case .window: "macwindow"
        case .currentScreen: "display"
        case .otherDisplays: "rectangle.on.rectangle"
        case .region: "viewfinder"
        }
    }

    var shortcut: String {
        switch self {
        case .window: "1"
        case .currentScreen: "2"
        case .otherDisplays: "3"
        case .region: "4"
        }
    }
}
