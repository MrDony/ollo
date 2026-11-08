// Sources/Ollo/Models/CaptureAction.swift
import Foundation

enum CaptureAction: String, CaseIterable, Identifiable {
    case window
    case currentScreen
    case otherScreen
    case region

    var id: Self { self }

    var title: String {
        switch self {
        case .window: "Window"
        case .currentScreen: "This screen"
        case .otherScreen: "Other screen"
        case .region: "Select region"
        }
    }

    var subtitle: String {
        switch self {
        case .window: "Choose an open window"
        case .currentScreen: "Capture this display"
        case .otherScreen: "Choose another display"
        case .region: "Drag to select an area"
        }
    }

    var symbol: String {
        switch self {
        case .window: "macwindow"
        case .currentScreen: "display"
        case .otherScreen: "rectangle.on.rectangle"
        case .region: "viewfinder"
        }
    }

    var shortcut: String {
        switch self {
        case .window: "1"
        case .currentScreen: "2"
        case .otherScreen: "3"
        case .region: "4"
        }
    }
}
