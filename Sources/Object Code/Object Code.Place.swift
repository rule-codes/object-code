extension `Object Code` {
    internal struct Place: Sendable, Hashable {
        var region: Region
        var offset: Int64
        var isExact: Bool
        var reach: Int64?
    }
}

extension `Object Code`.Place {
    static let elements: Int64 = 32
    static let lowest = Int64.min / 4
    static let end = Int64.max / 4

    init(region: `Object Code`.Region, offset: Int64, isExact: Bool) {
        self.init(region: region, offset: offset, isExact: isExact, reach: nil)
    }

    var isEndless: Bool { region == .frame && !isExact && reach == nil }

    var until: Int64 { isExact ? offset + 1 : reach.map { offset + $0 } ?? Self.end }

    func moved(by distance: Int64) -> Self {
        var place = self
        place.offset = max(offset &+ distance, Self.lowest)
        if !isExact, reach == nil, offset >= Self.elements { place.offset = max(place.offset, Self.elements) }
        return place
    }

    func moved(within bound: Int64?) -> Self {
        var place = self
        place.reach = isExact ? bound : `Object Code`.Bound.sum(reach, bound)
        place.isExact = false
        return place
    }

    var movedBack: Self {
        var place = self
        place.offset = offset >= Self.elements && region != .frame ? Self.elements : Self.lowest
        place.reach = nil
        place.isExact = false
        return place
    }

    func joined(_ other: Self) -> Self {
        guard self != other else { return self }
        var place = self
        place.isExact = false
        if isExact || other.offset >= offset {
            place.offset = min(offset, other.offset)
            let held = until - place.offset
            let given = other.until - place.offset
            let isEndless = (!isExact && reach == nil) || (!other.isExact && other.reach == nil)
            place.reach = isEndless ? nil : `Object Code`.Bound.grown(held, given)
        } else {
            place.offset = offset >= Self.elements && other.offset >= Self.elements ? Self.elements : Self.lowest
            place.reach = nil
        }
        return place
    }
}
