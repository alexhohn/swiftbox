import Foundation
import Network
import Observation

/// Whether the server can be reached: the network path (NWPathMonitor) and
/// the outcome of the last requests.
@MainActor
@Observable
final class ConnectivityModel {
    private(set) var isNetworkAvailable = true
    /// The last request failed with a network error.
    private(set) var serverUnreachable = false
    /// When the data on screen was last fetched from the server.
    private(set) var lastSync: Date?
    /// Quantity changes waiting for the network.
    var pendingChanges = 0
    /// Bumped when queued offline changes reach the server, so visible lists
    /// and detail screens can reload without a manual refresh.
    private(set) var inventoryRevision = 0

    /// Called when the network comes back (to replay queued changes).
    var onReconnect: (() -> Void)?

    private var monitor: NWPathMonitor?

    var isOffline: Bool { !isNetworkAvailable || serverUnreachable }

    init(monitorNetwork: Bool = true) {
        guard monitorNetwork else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(available: available) }
        }
        monitor.start(queue: DispatchQueue(label: "app.swiftbox.network"))
        self.monitor = monitor
    }

    func networkChanged(available: Bool) {
        let cameBack = available && !isNetworkAvailable
        isNetworkAvailable = available
        if cameBack {
            serverUnreachable = false
            onReconnect?()
        }
    }

    func bumpInventoryRevision() { inventoryRevision += 1 }

    func requestSucceeded(at date: Date = .now) {
        let wasOffline = serverUnreachable
        serverUnreachable = false
        lastSync = date
        if wasOffline { onReconnect?() }
    }

    func requestFailedOffline(cachedAt: Date?) {
        serverUnreachable = true
        if let cachedAt, lastSync == nil || cachedAt > lastSync! { lastSync = cachedAt }
    }

    /// « Hors ligne — données du 29/11 à 19:58 »
    func bannerText(locale: Locale = .current) -> String {
        guard let lastSync else { return String(localized: "Offline") }
        let day = lastSync.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(locale))
        let time = lastSync.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale))
        return String(localized: "Offline — data from \(day) at \(time)")
    }
}

/// A change cannot be sent while offline.
struct OfflineWriteError: LocalizedError {
    var errorDescription: String? {
        String(localized: "You are offline. Changes will be possible when the server is reachable again.")
    }
}

import SwiftUI

extension View {
    /// Disables a control that changes data on the server while offline.
    func disabledWhenOffline() -> some View {
        modifier(DisabledWhenOffline())
    }
}

private struct DisabledWhenOffline: ViewModifier {
    @Environment(ConnectivityModel.self) private var connectivity: ConnectivityModel?

    func body(content: Content) -> some View {
        content.disabled(connectivity?.isOffline ?? false)
    }
}

/// Explains why editing is unavailable, for forms.
struct OfflineEditingNotice: View {
    @Environment(ConnectivityModel.self) private var connectivity: ConnectivityModel?

    var body: some View {
        if connectivity?.isOffline ?? false {
            Section {
                Label("You are offline. Changes can be saved once the server is reachable again.", systemImage: "icloud.slash")
                    .foregroundStyle(.orange)
            }
        }
    }
}
