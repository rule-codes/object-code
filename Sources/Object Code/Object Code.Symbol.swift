extension `Object Code` {
    internal struct Symbol: Sendable, Hashable {
        let address: UInt64
        let location: Location
    }
}
