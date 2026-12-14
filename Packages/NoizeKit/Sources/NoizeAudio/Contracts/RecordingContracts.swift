// Owner: lead (contract). Spec: docs/10-BAN-THU.md.
// Data: Packages/NoizeKit/Sources/NoizeAudio/Resources/Recordings/recordings.json
import Foundation

/// `recordings.json`: the bundled recordings and how each catalog sound uses them.
/// A catalog sound listed in `sounds` plays from recordings; every other sound stays algorithmic.
/// Sound ids, engine/variant and exposed params in the catalog do not change.
public struct RecordingManifest: Codable, Sendable, Equatable {
    public var schemaVersion: Int                    // 1
    public var recordings: [String: RecordingSpec]   // key = recID = file name without extension
    public var sounds: [String: RecordedSoundSpec]   // key = catalog sound id
}

public enum RecordingKind: String, Codable, Sendable {
    /// Steady bed: plays random segments (any start, random length) joined by equal-power crossfades.
    case texture
    /// Periodic (waves): each cycle is the span between two adjacent `cuts`; cycles play in random order.
    case cycles
    /// Event source: the whole file, or each slice between adjacent `cuts`, is one event.
    case oneshot
}

public struct RecordingSpec: Codable, Sendable, Equatable {
    public var file: String               // "rain-forest.mp3", next to recordings.json
    public var kind: RecordingKind
    public var gainDb: Double             // brings the recording to the reference level (docs/10 §4)
    public var trim: [Double]?            // [start, end] seconds that may be used; nil = whole file
    public var segmentSeconds: [Double]?  // texture: [min, max] segment length; nil = [3, 8]
    public var crossfadeSeconds: Double?  // nil = 0.25 (texture), 0.6 (cycles), 0 (oneshot)
    public var cuts: [Double]?            // cycles, oneshot: cut points in seconds, ascending
    public var exclude: [[Double]]?       // [start, end] spans never played (noise, voices, cars)
    public var rootHz: Double?            // fundamental of pitched recordings, for `rate`
    /// oneshot: each event plays at 1 ± up to this much speed (and pitch), 0…0.1; nil = 0.03.
    /// Pitched events (bowls, bells) use ≤ 0.003 so overlapping strikes stay in tune.
    public var speedSpread: Double?
}

/// Generic controls the recording engine implements. Params of a sound drive them through `ParamMap`.
public enum ControlKind: String, Codable, Sendable, CaseIterable {
    case gainDb           // dB added to the whole layer (default 0)
    case bedPosition      // 0…1 position on the bed axis (default 0)
    case lowpassHz        // 20…20 000 (default 20 000 = off)
    case highpassHz       // 20…20 000 (default 20 = off)
    case tilt             // −1 darker … +1 brighter, ±6 dB shelf pair (default 0)
    case width            // 0 mono … 2 wide; 1 = unchanged (default 1)
    case wet              // 0…1 reverb amount (default 0)
    case motionDb         // 0…12 depth of slow random level drift, e.g. gusts (default 0)
    case rate             // 0.5…2 playback rate, changes pitch and speed (default 1)
    case cycleSeconds     // cycles: preferred cycle length; closer cycles are picked more often (default: no preference)
    case eventsPerMinute  // oneshot event rate (default 0)
    case eventGainDb      // dB added to events (default 0)
    case overlayDb        // level of the algorithmic engine run alongside; ≤ −60 = off (default 0 when `overlay` is set)
    case space            // 0…1 send into a long wide hall (T60 4.5 s) after the room; default 0 = off (wave 5)
}

/// Maps a catalog param onto a control value: input [a, b] → output [x, y], clamped outside [a, b].
public struct ParamMap: Codable, Sendable, Equatable {
    public var param: String      // param name in the catalog (exposed or not)
    public var input: [Double]    // [a, b]
    public var output: [Double]   // [x, y]
    public var curve: String?     // "lin" (default), "log" (interpolate log(output); output > 0) or "recip" (output = k / input, k = output[0]·input[0])
}

/// A constant (`value`) or a param mapping (`map`, wins when both are set).
/// Several entries of one kind: dB kinds (gainDb, eventGainDb, overlayDb, motionDb) add up; other kinds: the last one wins.
public struct ControlSpec: Codable, Sendable, Equatable {
    public var control: ControlKind
    public var value: Double?
    public var map: ParamMap?
}

public struct BedSpec: Codable, Sendable, Equatable {
    public var rec: String        // recID of kind texture or cycles
    public var at: Double         // 0…1 on the bedPosition axis, ascending; equal-power blend between neighbours
}

public struct EventSpec: Codable, Sendable, Equatable {
    public var recs: [String]     // recIDs of kind oneshot
    public var pan: [Double]?     // [min, max]; nil = [−0.7, 0.7]
    public var regularity: Double? // 0 = random (Poisson) … 1 = even spacing; nil = 0
}

public struct RecordedSoundSpec: Codable, Sendable, Equatable {
    public var beds: [BedSpec]             // may be empty when `events` is set
    public var events: EventSpec?
    /// nil = no algorithmic layer. Set (even `{}`) = also run the sound's own catalog engine/variant,
    /// with the layer's params plus these overrides, at `overlayDb`.
    public var overlay: [String: Double]?
    public var controls: [ControlSpec]
}
