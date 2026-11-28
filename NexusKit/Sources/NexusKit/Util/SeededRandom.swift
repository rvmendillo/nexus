import Foundation

/// Small deterministic PRNG (LCG) for reproducible sample data and layouts.
public struct SeededRandom: Sendable {
    public var state: UInt64
    public init(seed: UInt64) { state = seed }
    /// Uniform value in [0, 1).
    public mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
