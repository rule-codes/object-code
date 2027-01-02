extension `Object Code` {
    internal struct State: Sendable, Hashable {
        private(set) var registers = Self.open
        var memory: [Region: Content] = [:]
    }
}

extension `Object Code`.State {
    var size: Int { memory.values.reduce(registers.count) { $0 &+ $1.cells.count &+ 1 } }

    var holdsSecret: Bool { registers.contains(where: { $0.isSecret }) || memory.values.contains(where: { $0.isSecret }) }

    private static let open = `Object Code`.Location.all.map { $0 == .zero ? `Object Code`.Value(constant: 0) : .open }

    subscript(location: `Object Code`.Location) -> `Object Code`.Value {
        get { registers[location.index] }
        set { if location != .zero { registers[location.index] = newValue } }
    }

    func throwing(isARM: Bool) -> Bool? {
        let location = `Object Code`.Call.Convention.error(isARM: isARM)
        let error = self[location]
        if let isNone = error.isNone(error: location) { return !isNone }
        guard error.constant == nil, !error.isLost, error.bound == nil, !error.places.isEmpty else { return nil }
        return error.places.allSatisfy { $0.region.isAllocation && $0.isExact } ? true : nil
    }

    func joined(after previous: Self?) -> Self {
        guard var state = previous else { return self }
        _ = state.join(self)
        return state
    }

    mutating func join(_ other: Self, limits: [Int64] = []) -> Bool {
        guard self != other else { return false }
        var isChanged = false
        for (location, value) in zip(`Object Code`.Location.all, other.registers) where self[location] != value {
            let joined = self[location].joined(value, limits: limits)
            if joined != self[location] { isChanged = true }
            self[location] = joined
        }
        func join(_ content: `Object Code`.Content, in region: `Object Code`.Region) {
            let joined = (memory[region] ?? `Object Code`.Content()).joined(content, in: region)
            guard joined != memory[region] else { return }
            memory[region] = joined
            isChanged = true
        }
        for region in memory.keys where !region.isOwn && other.memory[region] == nil { join(`Object Code`.Content(), in: region) }
        for (region, content) in other.memory { join(content, in: region) }
        return isChanged
    }
}

extension `Object Code`.State {
    func places(of address: `Object Code`.Address, resolve: (`Object Code`.Target) -> `Object Code`.Place) -> `Object Code`.Value {
        var value = `Object Code`.Value()
        if let target = address.target {
            value = `Object Code`.Value(resolve(target))
        } else if let base = address.base {
            value = self[base]
        } else {
            value.constant = 0
        }
        if address.target != nil, let base = address.base { value = Self.sum(value, self[base]) }
        if let index = address.index { value = Self.sum(value, Self.scaled(self[index], by: address.scale)) }
        return Self.offset(value, by: address.displacement)
    }

    static func offset(_ value: `Object Code`.Value, by distance: Int64) -> `Object Code`.Value {
        let highest = value.highest
        var value = value
        value.constant = value.constant.map { $0 &+ distance }
        value.limit = `Object Code`.Bound.moved(value.limit, by: distance)
        if distance != 0 {
            value.symbol = nil
            value.capped = nil
            value.secretBytes = Self.carried(value.secretBytes)
        }
        let isHeld = (0...`Object Code`.Bound.largest).contains(distance)
        value.least = value.least.flatMap { isHeld ? $0 &+ distance : nil }
        value.most = value.bound == nil && distance.magnitude <= `Object Code`.Bound.largest.magnitude ? highest.map { $0 &+ distance } : nil
        let displaced = value.displacement &+ distance
        value.displacement = value.constant == nil && (0...`Object Code`.Bound.largest).contains(displaced) ? displaced : 0
        value.room?.most &+= distance
        value.floor?.most &-= distance
        value.places = value.places.map { $0.moved(by: distance) }
        return value
    }

    private static func carried(_ bytes: UInt8) -> UInt8 { bytes | (0 &- bytes) }

    static func scaled(_ value: `Object Code`.Value, by factor: Int64) -> `Object Code`.Value {
        guard factor != 1 else { return value }
        var result = `Object Code`.Value(
            isSecret: value.isSecret,
            constant: value.constant.map { $0 &* factor },
            limit: `Object Code`.Bound.scaled(value.limit, by: factor)
        )
        if (1...`Object Code`.Bound.largest).contains(factor) { result.least = value.least.map { $0 &* factor } }
        return result
    }

    static func shrunk(_ value: `Object Code`.Value, by distance: Int64) -> `Object Code`.Value {
        let constant = value.constant.flatMap { $0 >= 0 ? $0 >> distance : nil }
        return `Object Code`.Value(isSecret: value.isSecret, constant: constant, limit: constant == nil ? value.bound.map { ($0 &- 1) >> distance &+ 1 } : nil)
    }

    static func extent(_ count: `Object Code`.Value, of size: Int64) -> `Object Code`.Value {
        let end = `Object Code`.Bound.scaled(count.bound, by: size)
        return `Object Code`.Value(isSecret: count.isSecret, limit: end.map { max($0 &- 8, 1) })
    }

    static func extended(_ value: `Object Code`.Value, width: Int, isSigned: Bool) -> `Object Code`.Value {
        let sign = Int64(1) << Int64(8 &* width &- 1)
        let end = sign &* 2
        let constant = value.constant.map { constant in
            let low = constant & (end &- 1)
            return isSigned && low >= sign ? low &- end : low
        }
        let limit = isSigned ? value.limit.flatMap { $0 <= sign ? $0 : nil } : width < 4 ? min(value.limit ?? end, end) : value.limit
        return `Object Code`.Value(isSecret: value.isSecret, constant: constant, limit: constant == nil ? limit : nil)
    }

    static func sum(_ left: `Object Code`.Value, _ right: `Object Code`.Value) -> `Object Code`.Value {
        if let distance = right.constant { return offset(left, by: distance).secret(right.isSecret) }
        if let distance = left.constant { return offset(right, by: distance).secret(left.isSecret) }
        let isLost = (left.isLost && right.places.isEmpty) || (right.isLost && left.places.isEmpty)
        var value = `Object Code`.Value(isSecret: left.isSecret || right.isSecret, isLost: isLost)
        if let ended = ended(left, right) ?? ended(right, left) {
            value.places = ended.places
            value.limit = ended.limit
            return value
        }
        if let floor = floor(left, right) ?? floor(right, left) {
            value.floor = floor
            return value
        }
        let bases = bases(left, right)
        let number = left.places.isEmpty || !left.isBase && right.isBase ? left : right.places.isEmpty || !right.isBase && left.isBase ? right : nil
        let distance = left.places.isEmpty ? left.bound : right.places.isEmpty ? right.bound : nil
        let symbol = left.places.isEmpty ? left.symbol : right.places.isEmpty ? right.symbol : nil
        let low = number?.lower ?? 0
        for place in bases {
            let named = low > 0 ? nil : symbol.map { place.named($0, within: distance) }
            value.insert(named ?? place.raised(by: low, within: distance))
        }
        if bases.isEmpty { value.limit = `Object Code`.Bound.sum(left.bound, right.bound) }
        return value
    }

    private static func floor(_ negated: `Object Code`.Value, _ added: `Object Code`.Value) -> `Object Code`.Room? {
        added.places.isEmpty && added.bound != nil ? negated.floor : nil
    }

    private static func ended(_ named: `Object Code`.Value, _ other: `Object Code`.Value) -> `Object Code`.Value? {
        guard let room = other.room, other.places.isEmpty, (0...`Object Code`.Bound.largest).contains(room.most) else { return nil }
        if named.places.isEmpty {
            return named.symbol == room.symbol ? `Object Code`.Value(limit: room.most + 1) : nil
        }
        guard named.places.allSatisfy({ $0.symbol == room.symbol }) else { return nil }
        return `Object Code`.Value(places: named.places.map { $0.ending(at: room.most) })
    }

    static func rest(_ constant: Int64, _ taken: `Object Code`.Value, secret isSecret: Bool) -> `Object Code`.Value {
        var value = `Object Code`.Value(isSecret: isSecret, limit: constant + 1)
        value.room = taken.symbol.map { `Object Code`.Room(symbol: $0, most: constant) }
        return value
    }

    mutating func settle(_ number: `Object Code`.Region) {
        rename { value in value.places.removeAll { $0.region == number } }
    }

    mutating func raise(_ symbol: `Object Code`.Symbol, to least: Int64) {
        rename { value in
            guard let cap = value.capped, cap.symbol == symbol else { return }
            value.least = max(value.least ?? 0, min(least, cap.most))
        }
    }

    mutating func forget(_ symbol: `Object Code`.Symbol) {
        rename { value in
            if value.symbol == symbol { value.symbol = nil }
            if value.room?.symbol == symbol { value.room = nil }
            if value.floor?.symbol == symbol { value.floor = nil }
            if value.capped?.symbol == symbol { value.capped = nil }
            for index in value.places.indices where value.places[index].symbol == symbol { value.places[index].symbol = nil }
        }
    }

    func unnamed() -> Self {
        var state = self
        state.rename { value in
            value.symbol = nil
            value.room = nil
            value.floor = nil
            value.capped = nil
            for index in value.places.indices { value.places[index].symbol = nil }
        }
        return state
    }

    private mutating func rename(_ change: (inout `Object Code`.Value) -> Void) {
        for index in registers.indices { change(&registers[index]) }
        for (region, content) in memory {
            var content = content
            content.cells = content.cells.mapValues { value in
                var value = value
                change(&value)
                return value
            }
            if var rest = content.rest {
                change(&rest)
                content.rest = rest
            }
            memory[region] = content
        }
    }

    mutating func renew(_ region: `Object Code`.Region) {
        guard memory[region] != nil else { return }
        rename { value in
            guard value.places.contains(where: { $0.region == region }) else { return }
            let places = value.places
            value.places = []
            for var place in places {
                if place.region == region { place.region = region.earlier }
                value.insert(place)
            }
        }
        guard let content = memory.removeValue(forKey: region) else { return }
        memory[region.earlier] = memory[region.earlier]?.joined(content, in: region.earlier) ?? content
    }

    private static func bases(_ left: `Object Code`.Value, _ right: `Object Code`.Value) -> [`Object Code`.Place] {
        let places = left.places + right.places
        let (isLeft, isRight) = (left.isBase, right.isBase)
        guard isLeft == isRight else { return isLeft ? left.places : right.places }
        if isLeft { return places.filter { !$0.region.isLoaded } }
        let outside = places.filter { !$0.region.isInMetadata }
        return outside.isEmpty ? places : outside
    }

    static func difference(_ left: `Object Code`.Value, _ right: `Object Code`.Value) -> `Object Code`.Value {
        if let distance = right.constant { return offset(left, by: 0 &- distance).secret(right.isSecret) }
        var value = `Object Code`.Value(isSecret: left.isSecret || right.isSecret, isLost: left.isLost)
        if left.places.isEmpty, right.places.isEmpty, let room = left.room, let least = left.least, let taken = right.bound, taken - 1 <= least {
            value.room = room
            value.limit = room.most >= 0 && room.most < `Object Code`.Bound.largest ? room.most + 1 : nil
        }
        if left.places.isEmpty, right.places.isEmpty, value.bound == nil, let least = left.least, let bound = left.bound, let taken = right.bound, taken - 1 <= least {
            value.limit = bound
            value.least = least - (taken - 1)
        }
        if left.places.isEmpty, right.places.isEmpty, value.bound == nil, right.bound != nil { value.most = left.highest }
        for place in left.places { value.insert(place.movedBack) }
        return value
    }
}

extension `Object Code`.State {
    private static let count: Int64 = 16

    func read(_ place: `Object Code`.Place, width: Int) -> `Object Code`.Value {
        let content = memory[place.region] ?? `Object Code`.Content()
        let isWhole = width == 8 && place.offset & 7 == 0
        guard place.isExact else {
            var value = `Object Code`.Content.absent(place.region, `Object Code`.Place.lowest) ?? .open
            if let rest = content.rest, content.from < place.until &+ Int64(width) { value = value.joined(rest) }
            for (offset, cell) in content.cells where offset > place.offset &- 8 && offset < place.until &+ Int64(width) &- 1 {
                value = value.joined(cell)
            }
            value.isSecret = value.isSecret
            return isWhole ? value : `Object Code`.Value(isSecret: value.isSecret)
        }
        if place.region == .emptyArray, place.offset == Self.count { return `Object Code`.Value(constant: 0) }
        let first = place.offset & ~7
        var value = content.cells[first] ?? `Object Code`.Content.absent(place.region, first) ?? .open
        if !content.isSaved(first, in: place.region), let rest = content.covers(first, in: place.region) ?? content.covers(place.offset, in: place.region) { value = value.joined(rest) }
        guard !isWhole else { return value }
        let last = (place.offset &+ Int64(width) &- 1) & ~7
        let next = last == first ? 0 : (content.cells[last]?.secretBytes ?? 0) | (content.covers(last, in: place.region)?.secretBytes ?? 0)
        var narrow = `Object Code`.Value(constant: place.offset == first ? value.constant : nil)
        if width <= 8 {
            let both = UInt32(value.secretBytes) | UInt32(next) << 8
            narrow.secretBytes = UInt8(truncatingIfNeeded: both >> UInt32(place.offset & 7)) & Self.low(width)
        } else {
            narrow.isSecret = value.isSecret || next != 0
        }
        return narrow
    }

    private static func low(_ width: Int) -> UInt8 { UInt8(truncatingIfNeeded: (UInt32(1) << UInt32(min(width, 8))) &- 1) }

    mutating func write(_ value: `Object Code`.Value, to place: `Object Code`.Place, width: Int, isAlone: Bool) {
        guard place.region.isWritable else { return }
        var content = memory[place.region] ?? `Object Code`.Content()
        defer { memory[place.region] = content }
        guard place.isExact else {
            content.spread(value, over: place, width: width, in: place.region)
            return
        }
        let first = place.offset & ~7
        if width == 8, first == place.offset, isAlone, place.region.isStack {
            content.cells[first] = value
            return
        }
        let stored = width <= 8 ? value.secretBytes & Self.low(width) : value.isSecret ? .max : 0
        let shifted = UInt32(stored) << UInt32(place.offset & 7)
        for offset in Set([first, (place.offset &+ Int64(width) &- 1) & ~7]) {
            let held = content.cells[offset]
            if width == 8, first == place.offset, isAlone, place.region.isAllocation {
                content.cells[offset] = held?.joined(value) ?? value
            } else if width == 8, first == place.offset, isAlone, !place.region.isGlobal {
                var kept = value
                kept.secretBytes |= held?.secretBytes ?? 0
                content.cells[offset] = kept
            } else {
                var narrow = width == 8 ? value : `Object Code`.Value()
                narrow.secretBytes = UInt8(truncatingIfNeeded: offset == first ? shifted : shifted >> 8)
                var merged = (held ?? `Object Code`.Content.absent(place.region, offset) ?? .open).joined(narrow)
                if width < 4, isAlone, place.region.isStack, let held {
                    let covered = UInt32(Self.low(width)) << UInt32(place.offset & 7)
                    let overwritten = UInt8(truncatingIfNeeded: offset == first ? covered : covered >> 8)
                    merged.secretBytes = held.secretBytes & ~overwritten | narrow.secretBytes
                }
                content.cells[offset] = merged
            }
        }
    }

    static let counted: Int64 = 1024

    mutating func mark(_ place: `Object Code`.Place, count: Int64) {
        guard place.region.isWritable else { return }
        var content = memory[place.region] ?? `Object Code`.Content()
        let end = place.offset &+ count
        for first in stride(from: place.offset & ~7, to: end, by: 8) {
            var cell = content.cells[first] ?? `Object Code`.Content.absent(place.region, first) ?? .open
            for byte in 0..<8 where first &+ Int64(byte) >= place.offset && first &+ Int64(byte) < end { cell.secretBytes |= 1 << byte }
            content.cells[first] = cell
        }
        memory[place.region] = content
    }

    mutating func expose(_ place: `Object Code`.Place, isSecret: Bool) {
        guard place.region.isWritable else { return }
        var content = memory[place.region] ?? `Object Code`.Content()
        if isSecret {
            content.spread(`Object Code`.Value(isSecret: true), from: place.offset)
        } else {
            if let rest = content.rest { content.rest?.isSecret = place.offset <= content.from ? false : rest.isSecret }
            for offset in content.cells.keys where offset >= place.offset { content.cells[offset]?.isSecret = false }
        }
        memory[place.region] = content
    }

    func holdsSecret(at value: `Object Code`.Value) -> Bool {
        value.places.contains { place in
            guard let content = memory[place.region] else { return false }
            return content.rest?.isSecret == true || content.cells.contains { $0.key >= place.offset & ~7 && $0.value.isSecret }
        }
    }

    private func children(of parent: `Object Code`.Region, from offset: Int64) -> [`Object Code`.Place] {
        memory.keys.compactMap { region in
            guard case .loaded(parent, let at) = region.kind, at == `Object Code`.Place.lowest || at >= offset & ~7, memory[parent]?.cells[at] == nil else { return nil }
            return `Object Code`.Place(region: region, offset: 0, isExact: true)
        }
    }

    func reach(_ value: `Object Code`.Value) -> (isSecret: Bool, places: [`Object Code`.Place]) {
        var isSecret = value.isSecret
        var places: [`Object Code`.Place] = []
        var seen: [`Object Code`.Region: Int64] = [:]
        var pending = value.places
        while let place = pending.popLast() {
            let from = place.region.isStack ? place.offset : `Object Code`.Place.lowest
            if let held = seen[place.region], held <= from { continue }
            seen[place.region] = from
            places.append(`Object Code`.Place(region: place.region, offset: from, isExact: false))
            pending += children(of: place.region, from: from)
            guard let content = memory[place.region] else { continue }
            let held = content.cells.filter { $0.key >= from & ~7 }.map({ $0.value }) + (content.rest.map { [$0] } ?? [])
            isSecret = isSecret || held.contains(where: { $0.isSecret })
            pending += held.flatMap({ $0.places })
        }
        return (isSecret, places)
    }
}

extension `Object Code`.State {
    func regions(reaching isSought: (`Object Code`.Value) -> Bool) -> Set<`Object Code`.Region> {
        var users: [`Object Code`.Region: [`Object Code`.Region]] = [:]
        var pending: [`Object Code`.Region] = []
        for (region, content) in memory {
            if content.cells.values.contains(where: isSought) || content.rest.map(isSought) == true { pending.append(region) }
            for value in content.cells.values { for place in value.places { users[place.region, default: []].append(region) } }
            for place in content.rest?.places ?? [] { users[place.region, default: []].append(region) }
        }
        var found = Set(pending)
        while let region = pending.popLast() {
            for user in users[region] ?? [] where found.insert(user).inserted { pending.append(user) }
        }
        return found
    }

    func resumed(keeping results: [`Object Code`.Location], context: `Object Code`.Location) -> Self {
        var state = Self()
        for location in results + [context] { state[location] = self[location] }
        state.memory = memory
        state.memory[.frame] = nil
        return state
    }

    func trimmed(to results: [`Object Code`.Location]) -> Self {
        var state = Self()
        for location in results { state[location] = self[location] }
        var pending = results.flatMap { self[$0].places.map({ $0.region }) }
        for region in memory.keys {
            switch region.kind {
            case .entry, .loaded, .section, .code, .symbol: pending.append(region)
            case .frame, .allocation, .earlier: break
            }
        }
        var seen: Set<`Object Code`.Region> = [.frame]
        while let region = pending.popLast() {
            guard seen.insert(region).inserted, let content = memory[region] else { continue }
            state.memory[region] = content
            pending += content.cells.values.flatMap { $0.places.map({ $0.region }) } + (content.rest?.places.map({ $0.region }) ?? [])
        }
        return state.unnamed()
    }
}

extension `Object Code`.State {
    func settled(after previous: Self?) -> Self {
        var state = previous ?? self
        _ = state.join(self)
        for location in `Object Code`.Location.all { state[location] = state[location].unbounded }
        for (region, content) in state.memory {
            var content = content
            content.cells = content.cells.mapValues { $0.unbounded }
            content.rest = content.rest.map { $0.unbounded }
            if let held = previous?.memory[region], region != .frame, !region.isGlobal { content = content.grown(past: held) }
            state.memory[region] = content
        }
        return state
    }

    var widened: Self {
        var state = Self()
        for location in `Object Code`.Location.all { state[location] = self[location].widened }
        for (region, content) in memory {
            let isKept = region == .frame || region.isGlobal
            var wide = state.memory[region.widened] ?? `Object Code`.Content()
            for (offset, value) in content.cells {
                if isKept { wide.cells[offset] = value.widened } else { wide.spread(value.widened, from: `Object Code`.Place.lowest) }
            }
            if let rest = content.rest { wide.spread(rest.widened, from: isKept ? content.from : `Object Code`.Place.lowest) }
            state.memory[region.widened] = wide
        }
        return state
    }
}
