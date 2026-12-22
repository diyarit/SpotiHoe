// Interface for Apple's private TransitionPlanner Swift module (shipped in
// /System/Library/PrivateFrameworks/_SonicKit_MusicKit.framework on iOS 27 and
// _SonicKit_MusicKit_Packages on iOS 26). Built with library evolution so the
// real layout and conformance tables are read from the system at runtime; this
// module is never linked, only imported by SGAppleAutoMixPlanner.swift.
public struct Transition: Encodable {
    public func encode(to encoder: Encoder) throws { fatalError() }
}

public struct TransitionPlanner {
    // The planner's Configuration is a frozen 24-byte value (UInt64 + UInt8 plus padding) in
    // Apple's module; leaving it resilient made the system pass a pointer where the caller
    // expected it inline, corrupting Stack addresses inside Song.init.
    @frozen public struct Configuration {
        public var _storage: (UInt64, UInt8)
        public static var `default`: Configuration { fatalError() }
    }
    public enum TransitionSchedulingPolicy {}
    public enum FailureReason: Error {}
    public struct Criteria {
        public static var `default`: Criteria { fatalError() }
    }
    public struct Song {
        @frozen public struct ID {
            public var rawValue: String
            public init(_ id: String) { fatalError() }
        }
        public struct Context {}
        public enum Analysis: Codable {
            case _placeholder
            public init(from decoder: Decoder) throws { fatalError() }
            public func encode(to encoder: Encoder) throws { fatalError() }
        }
        public init(id: ID, duration: Double?, analysis: Analysis?, context: Context?) throws { fatalError() }
    }
    public init(configuration: Configuration) throws { fatalError() }
    public func transition(from: Song, to: Song, criteria: Criteria) throws -> Result<Transition, FailureReason> {
        fatalError()
    }
}
