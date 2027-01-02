import Foundation

/// A device's ask for what to stream (kind 6, `selectSource`): the source, and whether the device asked by
/// itself rather than for a person. To a host whose window list says `sourceRequest` 1 or more
/// (`WindowList.sourceRequest`), the payload is `{"source":<StreamSource>,"automatic":<bool>}`: `true` for
/// an automatic request (the Desktop after a window closed or timed out, the first list's Desktop, a pick
/// made again after a move) and `false` for a person's explicit pick. An older host gets the plain
/// `StreamSource` JSON it always decoded, and does what it always did. A host decoding kind 6 with
/// `Wire.decode(SourceRequest.self, ...)` reads both; `automatic` is nil for a legacy payload, whose intent
/// the old wire did not say.
public struct SourceRequest: Codable, Hashable, Sendable {
    /// The first host that understands the wrapper and `WindowList.sourceRequest` 1.
    public static let generation = 1

    public var source: StreamSource
    /// True when the device asks on its own initiative, never for a person; false for an explicit pick; nil for a
    /// legacy payload that does not say (an older client, or an older host's plain `StreamSource`).
    public var automatic: Bool?

    public init(source: StreamSource, automatic: Bool? = nil) {
        self.source = source
        self.automatic = automatic
    }

    /// Whether `host` (its `WindowList.sourceRequest`) understands the wrapper. Else a device sends the plain
    /// `StreamSource` JSON, which an older host knows.
    public static func offered(host: Int?) -> Bool { (host ?? 0) >= generation }

    private enum CodingKeys: String, CodingKey { case source, automatic }

    public init(from decoder: Decoder) throws {
        let keyed = try? decoder.container(keyedBy: CodingKeys.self)
        if let keyed, keyed.contains(.source) {
            source = try keyed.decode(StreamSource.self, forKey: .source)
            automatic = try keyed.decodeIfPresent(Bool.self, forKey: .automatic)
        } else {
            source = try StreamSource(from: decoder)
            automatic = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        guard let automatic else { try source.encode(to: encoder); return }
        var keyed = encoder.container(keyedBy: CodingKeys.self)
        try keyed.encode(source, forKey: .source)
        try keyed.encode(automatic, forKey: .automatic)
    }
}
