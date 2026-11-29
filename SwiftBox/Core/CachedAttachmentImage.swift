import SwiftUI
import UIKit

/// An attachment image that is kept on disk: shown from the cache at once
/// (and offline), then refreshed from the server.
struct CachedAttachmentImage<Placeholder: View, Failure: View>: View {
    let entityID: UUID
    let attachmentID: UUID
    @ViewBuilder var placeholder: () -> Placeholder
    @ViewBuilder var failure: () -> Failure

    @Environment(SessionModel.self) private var session
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                // Fills the frame it is given and never grows past it.
                Color.clear
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipped()
            } else if failed {
                failure()
            } else {
                placeholder()
            }
        }
        .task(id: attachmentID) { await load() }
    }

    private func load() async {
        if session.isDemo {
            // In memory, no network.
            if let file = try? await session.api?.downloadAttachment(entityID: entityID, attachmentID: attachmentID) {
                image = UIImage(data: file.data)
            }
            failed = image == nil
            return
        }
        let cache = session.cachingAPI?.cache
        if let data = cache?.image(attachmentID: attachmentID), let cached = UIImage(data: data) {
            image = cached
            if session.connectivity.isOffline { return }
        }
        guard let url = session.attachmentURL(entityID: entityID, attachmentID: attachmentID) else {
            failed = image == nil
            return
        }
        do {
            let (data, response) = try await SessionModel.urlSession.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let fresh = UIImage(data: data) else {
                failed = image == nil
                return
            }
            cache?.saveImage(data, attachmentID: attachmentID)
            image = fresh
        } catch {
            failed = image == nil
        }
    }
}

/// Banner shown at the top while the server cannot be reached.
struct OfflineBanner: View {
    @Environment(SessionModel.self) private var session

    var body: some View {
        let connectivity = session.connectivity
        if connectivity.isOffline {
            VStack(spacing: 2) {
                Label(connectivity.bannerText(), systemImage: "icloud.slash")
                    .font(.footnote.weight(.semibold))
                if connectivity.pendingChanges > 0 {
                    Text("\(connectivity.pendingChanges) change(s) will be sent when back online")
                        .font(.caption2)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.gradient, in: .capsule)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            .accessibilityElement(children: .combine)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
