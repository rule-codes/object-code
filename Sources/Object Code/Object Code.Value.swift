extension `Object Code` {
    internal struct Value: Sendable, Hashable {
        var isSecret = false
        var isLost = false
        var isClearBelow = false
        var constant: Int64?
        var limit: Int64?
        var least: Int64?
        var symbol: `Object Code`.Symbol?
        var room: `Object Code`.Room?
        var floor: `Object Code`.Room?
        var places: [Place] = []
    }
}

extension `Object Code`.Value {
    static let open = Self()
    static let most = 16

    init(_ place: `Object Code`.Place) { self.init(places: [place]) }

    var isGlobal: Bool { places.count == 1 && places[0].isExact && places[0].region.isGlobal }

    func secret(_ isSecret: Bool) -> Self {
        var value = self
        value.isSecret = value.isSecret || isSecret
        if isSecret { value.isClearBelow = false }
        return value
    }

    var isSecretBelow: Bool { isSecret && !isClearBelow }

    var bound: Int64? {
        guard let constant else { return limit }
        return constant >= 0 && constant < `Object Code`.Bound.largest ? constant + 1 : nil
    }

    func joined(_ other: Self, limits: [Int64] = []) -> Self {
        guard self != other else { return self }
        var value = self
        value.isSecret = isSecret || other.isSecret
        value.isLost = isLost || other.isLost
        value.isClearBelow = value.isSecret && !isSecretBelow && !other.isSecretBelow
        if constant != other.constant || limit != other.limit {
            value.constant = nil
            value.limit = `Object Code`.Bound.grown(bound, other.bound, limits: limits)
        }
        if least != other.least { value.least = nil }
        if symbol != other.symbol { value.symbol = nil }
        if room != other.room { value.room = nil }
        if floor != other.floor { value.floor = nil }
        if value.isLost { value.places = [] }
        for place in other.places { value.insert(place) }
        return value
    }

    mutating func insert(_ place: `Object Code`.Place) {
        guard !isLost else { return }
        if let held = places.firstIndex(where: { $0.region == place.region }) {
            places[held] = places[held].joined(place)
        } else if places.count < Self.most {
            places.append(place)
        } else {
            places = []
            isLost = true
        }
    }
}
