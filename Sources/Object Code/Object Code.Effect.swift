extension `Object Code` {
    internal enum Effect: Hashable {
        case constant(Location, Int64)
        case move(Location, Location)
        case offset(Location, Location, Int64)
        case mask(Location, [Location])
        case set(Location, Location, bits: Int64)
        case common(Location, [Location], mask: Int64)
        case sum(Location, Location, Location)
        case difference(Location, Location, Location)
        case mix(Location, [Location])
        case byte(Location, Location)
        case insert(Location, Location)
        case narrow(Location, Location)
        case scale(Location, Location, Int64)
        case shrink(Location, Location, by: Int64)
        case extent(Location, Location, Int64)
        case extend(Location, Location, width: Int, isSigned: Bool)
        case bound(Location, Int64)
        case compare(Location, Int64)
        case order(Location, Location)
        case test(Location)
        case choose(Location, [Location], by: [Location])
        case select(Location, Location, or: Location, when: `Object Code`.Condition?)
        case flip(Location, Location, Int64)
        case invert(Location, Location)
        case address(Location, Address)
        case load([Location], Address, width: Int)
        case store([Location], Address, width: Int)
        case time([Location])
        case unknown([Location])
    }
}

extension `Object Code`.Effect {
    var isMemory: Bool {
        switch self {
        case .load, .store: true
        default: false
        }
    }

    var reads: [`Object Code`.Location] {
        switch self {
        case .constant, .bound, .compare, .order, .test: []

        case .move(_, let from), .offset(_, let from, _), .narrow(_, let from), .byte(_, let from), .insert(_, let from), .scale(_, let from, _), .shrink(_, let from, _), .extent(_, let from, _),
            .extend(_, let from, _, _):
            [from]

        case .mask(_, let from), .common(_, let from, _), .mix(_, let from), .time(let from), .unknown(let from): from
        case .sum(_, let left, let right), .difference(_, let left, let right): [left, right]
        case .choose(_, let from, let conditions): from + conditions
        case .select(_, let from, let other, _): [other, from, .flags]
        case .flip(_, let from, _), .invert(_, let from), .set(_, let from, _): [from]
        case .address(_, let address), .load(_, let address, _): address.locations
        case .store(let from, let address, _): from + address.locations
        }
    }

    var writes: [`Object Code`.Location] {
        switch self {
        case .constant(let into, _), .move(let into, _), .offset(let into, _, _), .mask(let into, _), .set(let into, _, _), .common(let into, _, _), .sum(let into, _, _),
            .difference(let into, _, _), .narrow(let into, _), .byte(let into, _), .insert(let into, _), .scale(let into, _, _), .shrink(let into, _, _), .extent(let into, _, _),
            .extend(let into, _, _, _), .mix(let into, _), .choose(let into, _, _), .address(let into, _),
            .select(let into, _, _, _), .flip(let into, _, _), .invert(let into, _):
            [into]

        case .load(let into, _, _): into
        case .store, .time, .unknown, .bound, .compare, .order, .test: []
        }
    }
}
