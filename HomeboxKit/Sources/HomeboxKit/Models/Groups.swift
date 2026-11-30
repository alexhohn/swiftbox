import Foundation

/// A member of the current collection, as returned by `/v1/groups/members`.
public struct GroupMember: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var email: String
}

/// An invitation to the current collection. `token` is only returned to the
/// creator, so treat it like a secret.
public struct GroupInvitation: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var token: String?
    public var expiresAt: Date?
    public var uses: Int
}

public struct GroupInvitationCreation: Codable, Hashable, Sendable {
    public var uses: Int
    public var expiresAt: Date?

    public init(uses: Int, expiresAt: Date? = nil) {
        self.uses = uses
        self.expiresAt = expiresAt
    }
}

/// Result of accepting an invitation token.
public struct GroupInvitationAcceptance: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
}
