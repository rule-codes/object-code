extension `Object Code` {
    internal struct Place: Sendable, Hashable {
        var region: Region
        private(set) var offset: Int64
        var isExact: Bool
        var reach: Int64?
        var symbol: `Object Code`.Symbol?
    }
}

extension `Object Code`.Place {
    static let elements: Int64 = 32
    static let listed: Int64 = 128
    static let lowest = Int64.min / 4
    static let end = Int64.max / 4 + 1

    init(region: `Object Code`.Region, offset: Int64, isExact: Bool) {
        let isHeld = offset.magnitude < Self.end.magnitude
        self.init(region: region, offset: isHeld ? offset : Self.lowest, isExact: isExact && isHeld, reach: nil, symbol: nil)
    }

    var isEndless: Bool { region == .frame && !isExact && reach == nil }

    var until: Int64 { isExact ? offset &+ 1 : reach.map { offset &+ $0 } ?? Self.end }

    func moved(by distance: Int64) -> Self {
        let isBehind = !isExact && reach == nil && offset >= Self.elements
        let target = isBehind ? max(offset &+ distance, Self.elements) : offset &+ distance
        var place = Self(region: region, offset: target, isExact: isExact)
        if place.offset == target { (place.reach, place.symbol) = (reach, symbol) }
        return place
    }

    func moved(within bound: Int64?) -> Self {
        var place = self
        place.reach = isExact ? bound : `Object Code`.Bound.sum(reach, bound)
        place.isExact = false
        place.symbol = nil
        return place
    }

    func raised(by least: Int64, within bound: Int64?) -> Self {
        guard least > 0, least < bound ?? .max else { return moved(within: bound) }
        return moved(by: least).moved(within: bound.map { $0 &- least })
    }

    func named(_ symbol: `Object Code`.Symbol, within bound: Int64?) -> Self {
        var place = moved(within: bound)
        if isExact { place.symbol = symbol }
        return place
    }

    func ending(at most: Int64) -> Self {
        var place = self
        (place.reach, place.symbol, place.isExact) = (most + 1, nil, false)
        return place
    }

    var first: Int64 { offset >= Self.elements && region != .frame ? Self.elements : Self.lowest }

    var movedBack: Self { Self(region: region, offset: first, isExact: false) }

    var widened: Self {
        guard !region.isGlobal, region != .frame else { return self }
        return Self(region: region.widened, offset: Self.lowest, isExact: false)
    }

    func joined(_ other: Self) -> Self {
        guard self != other else { return self }
        var place = self
        place.isExact = false
        if symbol != other.symbol { place.symbol = nil }
        let low = min(offset, other.offset)
        let covered = max(until, other.until) &- low
        if region.isGiven, covered <= Self.listed {
            place.offset = low
            place.reach = covered
        } else if isExact || other.offset >= offset {
            place.offset = min(offset, other.offset)
            let held = until &- place.offset
            let given = other.until &- place.offset
            let isEndless = (!isExact && reach == nil) || (!other.isExact && other.reach == nil)
            place.reach = isEndless ? nil : `Object Code`.Bound.grown(held, given)
        } else {
            place.offset = other.offset >= Self.elements ? Self.elements : Self.lowest
            place.reach = nil
        }
        return place
    }
}
