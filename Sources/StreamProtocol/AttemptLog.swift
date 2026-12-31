import Foundation

/// Privacy-safe correlation lines for one connection attempt between a device and this Mac: a
/// random UUID the device makes for each connection, its own Hello's optional `attempt` field, and
/// short milestone and closure lines both sides write with that same id. Pure: Foundation and the
/// wire's own Goodbye reasons, so it is checked on its own with swiftc.
///
/// A line holds only the UUID, the side, an event word and lower-case token fields. Nothing a
/// person typed, no address, key or paired name belongs in it: callers pass only the tokens this
/// type takes, and it refuses anything else rather than writing a line that could forge another
/// or carry private text.
public struct AttemptLog: Sendable {
    public enum Side: String, Sendable { case host, device }
    /// Who closed the connection; `unknown` where an end alone cannot tell (a reset, a bare cancel).
    public enum Initiator: String, Sendable { case host, device, network, unknown }

    public let id: String
    public let side: Side
    private var closed = false
    private var saidOnce: Set<String> = []

    /// A log for a known id (nil when the id is absent or not a UUID: an older peer sends none).
    public init?(id: String?, side: Side) {
        guard let id = AttemptLog.validID(id) else { return nil }
        self.id = id
        self.side = side
    }

    /// A log for a new attempt: a random version-4 UUID, lower case as the wire's own.
    public static func make(side: Side) -> AttemptLog {
        AttemptLog(id: UUID().uuidString.lowercased(), side: side)!
    }

    /// The canonical lower-case UUID for `raw`, or nil when it is not a canonical 36-character UUID
    /// (braces, spaces, another length and a newline are all refused).
    public static func validID(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count == 36 else { return nil }
        for (i, b) in raw.utf8.enumerated() {
            if i == 8 || i == 13 || i == 18 || i == 23 {
                guard b == 0x2D else { return nil }
            } else {
                guard (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66) else { return nil }
            }
        }
        guard let uuid = UUID(uuidString: raw) else { return nil }
        return uuid.uuidString.lowercased()
    }

    /// A safe line token: 1 to 40 lower-case ASCII letters, digits, hyphen or underscore.
    public static func token(_ raw: String) -> String? {
        guard (1...40).contains(raw.utf8.count) else { return nil }
        let ok = raw.utf8.allSatisfy {
            ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2D || $0 == 0x5F
        }
        return ok ? raw : nil
    }

    /// A Goodbye reason as a fixed, lower-case token; a reason this build does not know is
    /// `other`, never repeated text from the peer.
    public static func goodbyeReasonToken(_ reason: String?) -> String {
        guard let reason, !reason.isEmpty else { return "unreadable" }
        switch reason {
        case Goodbye.removed: return "removed"
        case Goodbye.remoteOff: return "remote-off"
        case Goodbye.internetOff: return "internet-off"
        case Goodbye.quit: return "quit"
        case Goodbye.busy: return "busy"
        case Goodbye.pairingRequired: return "pairing-required"
        case Goodbye.update: return "update"
        case Goodbye.restarting: return "restarting"
        default: return "other"
        }
    }

    /// AVFoundation's total includes dropped frames. Only a net increase counts as a picture.
    public static func framesShown(total: Int, dropped: Int) -> Int {
        max(0, total - max(0, dropped))
    }

    /// A POSIX error code as the reason token `posix-<code>`: never the error's text, which may
    /// name an address or interface.
    public static func networkReason(_ code: Int32) -> String { "posix-\(code)" }

    /// One milestone line, or nil after this attempt closed (or for an event already said with
    /// `once`). No line is written for an invalid token, so private text cannot slip into the log.
    public mutating func line(event: String, details: [(String, String)] = [], once: Bool = false) -> String? {
        guard !closed, let event = AttemptLog.token(event) else { return nil }
        if once {
            if saidOnce.contains(event) { return nil }
            saidOnce.insert(event)
        }
        return AttemptLog.format(id: id, side: side, event: event, details: details)
    }

    /// The attempt's one closure line with who closed it and why; nil if it was already closed or a
    /// token is invalid.
    public mutating func close(by: Initiator, reason: String, details: [(String, String)] = []) -> String? {
        guard !closed, let reason = AttemptLog.token(reason) else { return nil }
        guard let line = AttemptLog.format(id: id, side: side, event: "closed",
                                           details: [("by", by.rawValue), ("reason", reason)] + details) else { return nil }
        closed = true
        return line
    }

    private static func format(id: String, side: Side, event: String, details: [(String, String)]) -> String? {
        var text = "Attempt \(id): \(side.rawValue) \(event)"
        for (key, value) in details {
            guard let k = token(key), let v = token(value) else { return nil }
            text += " \(k)=\(v)"
        }
        return text
    }
}
