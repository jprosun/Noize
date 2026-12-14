/// A generator whose audio is produced on the `noize.engine.feeder` queue into rings that its render thread only
/// reads (imported sounds, recordings). `ImportedFeeder` prefills it before the node is attached, then calls
/// `feed` every tick while it is alive.
protocol FeederClient: AnyObject {
    /// Feeder queue. Produces enough audio for the first render calls (opens files on first use).
    func prefill()
    /// Feeder queue, every tick. `boosted` after an underrun: produce more per tick.
    func feed(boosted: Bool)
    /// Render calls that ran short of data so far (read on the feeder queue; approximate).
    var underrunCount: Int { get }
}
