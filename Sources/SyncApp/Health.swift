import AppKit
import SwiftUI

/// A one-glance summary of the app's state, shared by the menu bar icon and the Settings header.
enum Health {
    case syncing, error, needsReview, active, paused, notConfigured

    var label: String {
        switch self {
        case .syncing: return "Syncing"
        case .error: return "Needs attention"
        case .needsReview: return "Review required"
        case .active: return "Sync on"
        case .paused: return "Paused"
        case .notConfigured: return "Not set up"
        }
    }
    var color: NSColor {
        switch self {
        case .syncing: return .systemBlue
        case .error: return .systemRed
        case .needsReview: return .systemOrange
        case .active: return .systemGreen
        case .paused, .notConfigured: return .systemGray
        }
    }
    var swiftUIColor: Color { Color(nsColor: color) }
    var symbol: String {
        switch self {
        case .syncing: return "arrow.triangle.2.circlepath"
        case .error: return "exclamationmark.triangle.fill"
        case .needsReview: return "list.bullet.rectangle.fill"
        case .active: return "checkmark.circle.fill"
        case .paused: return "pause.circle.fill"
        case .notConfigured: return "gearshape.fill"
        }
    }
    /// Template symbol for the status item; shape (not colour) conveys state in the menu bar.
    var menuSymbol: String {
        switch self {
        case .syncing: return "arrow.triangle.2.circlepath"
        case .error: return "exclamationmark.triangle"
        case .needsReview: return "bookmark.circle.fill"
        case .active: return "bookmark.circle"
        case .paused, .notConfigured: return "bookmark.slash"
        }
    }
}

extension AppModel {
    var health: Health {
        if busy { return .syncing }
        if lastError != nil { return .error }
        if preview != nil { return .needsReview }
        if configuration.approvedKey == nil || configuration.approvedKey != configuration.pairKey { return .notConfigured }
        return configuration.enabled ? .active : .paused
    }
}
