extension `Object Code` {
    internal struct Value: Sendable, Hashable {
        var secretBytes: UInt8 = 0
        var isLost = false
        var constant: Int64?
        var limit: Int64?
        var least: Int64?
        var most: Int64?
        var symbol: `Object Code`.Symbol?
        var room: `Object Code`.Room?
        var floor: `Object Code`.Room?
        var capped: `Object Code`.Room?
        var displacement: Int64 = 0
        var places: [Place] = []
    }
}

extension `Object Code`.Value {
    static let open = Self()
    static let most = 16

    init(
        isSecret: Bool = false,
        isLost: Bool = false,
        constant: Int64? = nil,
        limit: Int64? = nil,
        places: [`Object Code`.Place] = []
    ) {
        self.secretBytes = isSecret ? .max : 0
        self.isLost = isLost
        self.constant = constant
        self.limit = limit
        self.places = places
    }

    init(_ place: `Object Code`.Place) { self.init(places: [place]) }

    var isSecret: Bool {
        get { secretBytes != 0 }
        set { secretBytes = newValue ? .max : 0 }
    }

    var isSavedRegister: Bool {
        guard places.count == 1, !isSecret, places[0].isExact, places[0].offset == 0, case .entry(let location) = places[0].region.kind else { return false }
        return `Object Code`.Call.Convention.isNeverGiven(location)
    }

    var isBase: Bool { places.contains { !$0.region.isLoaded } }

    var isGlobal: Bool { places.count == 1 && places[0].isExact && places[0].region.isGlobal }

    func secret(_ isSecret: Bool) -> Self {
        var value = self
        if isSecret { value.isSecret = true }
        return value
    }

    var isSecretBelow: Bool { secretBytes & 1 != 0 }

    var bound: Int64? {
        guard let constant else { return limit }
        return constant >= 0 && constant < `Object Code`.Bound.largest ? constant + 1 : nil
    }

    var lower: Int64? { least ?? (bound == nil ? displacement : nil) }

    var highest: Int64? { bound.map { $0 &- 1 } ?? most }

    private var lowest: Int64? { least ?? constant.flatMap { (1...`Object Code`.Bound.largest).contains($0) ? $0 : nil } }

    func isNone(error: `Object Code`.Location) -> Bool? {
        if let constant { return constant == 0 ? true : (1...`Object Code`.Bound.largest).contains(constant) ? false : nil }
        if limit == 1 || self == Self(`Object Code`.Place(region: .entry(error), offset: 0, isExact: true)) { return true }
        return least.map({ $0 > 0 }) == true ? false : nil
    }

    var unbounded: Self {
        var value = self
        value.constant = nil
        value.limit = nil
        value.least = nil
        value.most = nil
        value.symbol = nil
        value.room = nil
        value.floor = nil
        value.capped = nil
        value.displacement = 0
        return value
    }

    var widened: Self {
        var value = unbounded
        value.places = []
        for place in places { value.insert(place.widened) }
        return value
    }

    func joined(_ other: Self, limits: [Int64] = []) -> Self {
        guard self != other else { return self }
        var value = self
        value.secretBytes = secretBytes | other.secretBytes
        value.isLost = isLost || other.isLost
        if constant != other.constant || limit != other.limit {
            value.constant = nil
            value.limit = `Object Code`.Bound.grown(bound, other.bound, limits: limits)
        }
        value.most = value.bound == nil ? highest.flatMap { held in other.highest.flatMap { `Object Code`.Bound.grown(held, $0) } } : nil
        value.least = lowest.flatMap { held in other.lowest.map { min(held, $0) } }
        if symbol != other.symbol { value.symbol = nil }
        if room != other.room { value.room = nil }
        if floor != other.floor { value.floor = nil }
        if capped != other.capped { value.capped = nil }
        value.displacement = min(displacement, other.displacement)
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
