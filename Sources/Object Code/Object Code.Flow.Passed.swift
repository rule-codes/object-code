extension `Object Code`.Flow {
    internal struct Passed {
        private(set) var state = `Object Code`.State()
        private let caller: `Object Code`.State
        private let interesting: Set<`Object Code`.Region>
        private let stack: Int64?
        private(set) var demands: [(place: `Object Code`.Place, width: Int64)] = []
    }
}

extension `Object Code`.Flow.Passed {
    init(_ caller: `Object Code`.State, arguments: [`Object Code`.Location], error: `Object Code`.Location, demanded: `Object Code`.Flow.Demand, stack: Int64?) {
        self.caller = caller
        self.stack = stack
        interesting = caller.regionsReachingSecret
        var pending: [(region: `Object Code`.Region, places: [`Object Code`.Place])] = []
        for location in arguments {
            let value = caller[location]
            state[location] = Self.named(value, .entry(location.index))
            if !value.isGlobal, !value.places.isEmpty { pending.append((.entry(location.index), value.places)) }
        }
        if let stack, demanded.ranges[.frame] != nil {
            pending.append((.frame, [`Object Code`.Place(region: .frame, offset: stack, isExact: true)]))
        }
        state[error] = `Object Code`.Value(`Object Code`.Place(region: .entry(error.index), offset: 0, isExact: true))
        var seen: Set<`Object Code`.Region> = []
        while let (region, places) = pending.popLast() {
            guard seen.insert(region).inserted else { continue }
            pending += pass(places, as: region, demanded: demanded)
        }
        for (region, content) in caller.memory where region.isGlobal && content.isSecret {
            var copy = content
            for offset in copy.cells.keys { copy.cells[offset]?.places = [] }
            copy.rest?.places = []
            state.memory[region] = copy
        }
    }

    private static func named(_ value: `Object Code`.Value, _ region: `Object Code`.Region) -> `Object Code`.Value {
        if value.places.isEmpty || value.isGlobal { return `Object Code`.Value(isSecret: value.isSecret, isLost: value.isLost, places: value.places) }
        return `Object Code`.Value(isSecret: value.isSecret, places: [`Object Code`.Place(region: region, offset: 0, isExact: true)])
    }

    private func matters(_ value: `Object Code`.Value, in region: `Object Code`.Region) -> Bool {
        value.isSecret || value.isLost || value.places.contains { interesting.contains($0.region) } || (region == .frame && !value.places.isEmpty)
    }

    private mutating func pass(
        _ places: [`Object Code`.Place],
        as region: `Object Code`.Region,
        demanded: `Object Code`.Flow.Demand
    ) -> [(region: `Object Code`.Region, places: [`Object Code`.Place])] {
        var copy = `Object Code`.Content()
        var further: [(region: `Object Code`.Region, places: [`Object Code`.Place])] = []
        func passed(_ value: `Object Code`.Value, at offset: Int64) -> `Object Code`.Value {
            let below = region.loaded(at: offset)
            guard below != region else { return `Object Code`.Value(isSecret: value.isSecret) }
            if !value.places.isEmpty, !value.isGlobal { further.append((below, value.places)) }
            return Self.named(value, below)
        }
        for place in places {
            for range in demanded.ranges[region] ?? [] {
                var held = place.moved(by: range.lowerBound)
                held.isExact = place.isExact && range.upperBound != `Object Code`.Flow.Demand.end
                demands.append((held, range.upperBound - range.lowerBound))
            }
            guard let content = caller.memory[place.region], region == .frame || interesting.contains(place.region) else { continue }
            for (offset, value) in content.cells where matters(value, in: region) {
                guard !place.isExact || demanded.contains(region, offset - place.offset & ~7) else { continue }
                if place.isExact {
                    let at = offset - place.offset & ~7
                    let value = passed(value, at: at)
                    copy.cells[at] = copy.cells[at]?.joined(value) ?? value
                } else {
                    guard offset > place.offset - 8, offset < place.until else { continue }
                    copy.spread(passed(value, at: `Object Code`.Place.lowest), from: 0)
                }
            }
            if let rest = content.rest, matters(rest, in: region) {
                let from = place.isExact ? max(content.from - place.offset, `Object Code`.Place.lowest) : 0
                guard demanded.reaches(region, from: from) else { continue }
                copy.spread(passed(rest, at: `Object Code`.Place.lowest), from: from)
            }
        }
        if !copy.cells.isEmpty || copy.rest != nil { state.memory[region] = copy }
        return further
    }
}

extension `Object Code`.Flow.Passed {
    private func original(_ place: `Object Code`.Place, from address: UInt64) -> [`Object Code`.Place] {
        func moved(_ held: `Object Code`.Place) -> `Object Code`.Place {
            var copy = held.moved(by: place.offset)
            copy.isExact = held.isExact && place.isExact
            copy.reach = copy.isExact ? nil : `Object Code`.Bound.sum(held.isExact ? 1 : held.reach, place.isExact ? 1 : place.reach)
            return copy
        }
        switch place.region.kind {
        case .frame: return []
        case .entry(let index): return caller.registers[index].places.map(moved)

        case .allocation:
            var copy = place
            copy.region = place.region.called(from: address)
            return [copy]

        case .section, .symbol: return [place]

        case .loaded(let parent, let offset):
            let isExact = offset != `Object Code`.Place.lowest
            let parents: [`Object Code`.Place]
            if parent == .frame {
                parents = stack.map { [`Object Code`.Place(region: .frame, offset: $0 + (isExact ? offset : 0), isExact: isExact)] } ?? []
            } else {
                parents = original(`Object Code`.Place(region: parent, offset: isExact ? offset : 0, isExact: isExact), from: address)
            }
            return parents.flatMap { caller.read($0, width: 8).places.map(moved) }
        }
    }

    func returned(_ value: `Object Code`.Value, from address: UInt64) -> `Object Code`.Value {
        var copy = `Object Code`.Value(isSecret: value.isSecret, isLost: value.isLost, constant: value.constant, limit: value.limit)
        for place in value.places {
            for held in original(place, from: address) { copy.insert(held) }
        }
        return copy
    }

    func merge(
        _ content: `Object Code`.Content,
        of region: `Object Code`.Region,
        into state: inout `Object Code`.State,
        from address: UInt64
    ) {
        let targets = original(`Object Code`.Place(region: region, offset: 0, isExact: true), from: address)
        let isReplaced = !region.isAllocation && targets.count == 1
        let cells = content.cells.map { (offset: $0.key, value: returned($0.value, from: address)) }
        let rest = content.rest.map { returned($0, from: address) }
        for target in targets {
            var merged = state.memory[target.region] ?? `Object Code`.Content()
            for (offset, value) in cells {
                guard target.isExact else {
                    merged.spread(value, over: target.moved(by: offset), width: 8, in: target.region)
                    continue
                }
                let place = (target.offset + offset) & ~7
                merged.cells[place] = isReplaced ? value : merged.cells[place]?.joined(value) ?? value
            }
            if let rest {
                let from = max(content.from + target.offset, `Object Code`.Place.lowest)
                if isReplaced, target.isExact, from <= merged.from {
                    merged.rest = value(rest, keeping: merged.rest)
                    merged.from = from
                } else {
                    merged.spread(rest, from: from)
                }
            }
            state.memory[target.region] = merged
        }
    }

    private func value(_ rest: `Object Code`.Value, keeping held: `Object Code`.Value?) -> `Object Code`.Value {
        var value = held?.joined(rest) ?? rest
        value.isSecret = rest.isSecret
        return value
    }
}
