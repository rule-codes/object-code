extension `Object Code`.Flow {
    internal struct Demand: Hashable {
        private(set) var spans: [`Object Code`.Region: Set<Span>] = [:]
    }
}

extension `Object Code`.Flow.Demand {
    mutating func insert(_ place: `Object Code`.Place, width: Int64) {
        guard place.region.isGiven || (place.region == .frame && place.offset >= 0) else { return }
        let until = min(place.until &- 1 &+ width, `Object Code`.Place.end)
        spans[place.region, default: []].insert(Span(from: place.offset & ~7, until: until))
    }

    func contains(_ region: `Object Code`.Region, _ offset: Int64) -> Bool {
        spans[region]?.contains { $0.from <= offset && offset < $0.until } ?? false
    }

    func first(_ region: `Object Code`.Region, from offset: Int64, through last: Int64) -> Int64? {
        let start = spans[region]?.lazy.filter { $0.until > offset && $0.from <= last }.map({ $0.from }).min()
        return start.map { max($0, offset & ~7) }
    }
}
