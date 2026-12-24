extension `Object Code`.Flow {
    internal struct Demand: Hashable {
        private(set) var ranges: [`Object Code`.Region: Set<Range<Int64>>] = [:]
    }
}

extension `Object Code`.Flow.Demand {
    static let end = Int64.max / 4

    mutating func insert(_ place: `Object Code`.Place, width: Int64) {
        guard place.region.isGiven || (place.region == .frame && place.offset >= 0) else { return }
        let start = place.offset & ~7
        ranges[place.region, default: []].insert(start..<(place.until >= Self.end ? Self.end : max(place.until - 1 + max(width, 1), start + 1)))
    }

    func contains(_ region: `Object Code`.Region, _ offset: Int64) -> Bool {
        ranges[region]?.contains { $0.contains(offset) } ?? false
    }

    func reaches(_ region: `Object Code`.Region, from offset: Int64) -> Bool {
        ranges[region]?.contains { $0.upperBound > offset } ?? false
    }
}
