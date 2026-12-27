extension `Object Code`.Location {
    internal struct Lanes: Hashable {
        let low: `Object Code`.Location
        let high: `Object Code`.Location
    }
}

extension `Object Code`.Location.Lanes {
    init(register: Int) {
        self.init(low: `Object Code`.Location(index: 32 &+ register), high: `Object Code`.Location(index: 64 &+ register))
    }

    var all: [`Object Code`.Location] { [low, high] }

    func lane(isHigh: Bool) -> `Object Code`.Location { isHigh ? high : low }
}
