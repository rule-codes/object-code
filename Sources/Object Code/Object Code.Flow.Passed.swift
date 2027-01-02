extension `Object Code`.Flow {
    internal struct Passed {
        private(set) var state = `Object Code`.State()
        private let caller: `Object Code`.State
        private let interesting: Set<`Object Code`.Region>
        private let stack: Int64?
        private let leads: (`Object Code`.Place) -> Bool
        private let origins = Origins()
        private(set) var demands: [(place: `Object Code`.Place, width: Int64)] = []
    }
}

extension `Object Code`.Flow.Passed {
    init(
        _ caller: `Object Code`.State,
        arguments: [`Object Code`.Location],
        error: `Object Code`.Location,
        demanded: `Object Code`.Flow.Demand,
        stack: Int64?,
        leads: @escaping (`Object Code`.Place) -> Bool
    ) {
        self.caller = caller
        self.stack = stack
        self.leads = leads
        interesting = caller.regions { $0.isSecret || $0.places.contains(where: leads) }
        var pending: [(region: `Object Code`.Region, places: [`Object Code`.Place])] = []
        for location in arguments {
            let value = caller[location]
            state[location] = named(value, .entry(location))
            if !isKept(value), !value.places.isEmpty { pending.append((.entry(location), value.places)) }
        }
        if let stack, demanded.spans[.frame] != nil {
            pending.append((.frame, [`Object Code`.Place(region: .frame, offset: stack, isExact: true)]))
        }
        state[error] = `Object Code`.Value(`Object Code`.Place(region: .entry(error), offset: 0, isExact: true))
        var seen: [`Object Code`.Region: Set<`Object Code`.Place>] = [:]
        while let (region, places) = pending.popLast() {
            pending += pass(places.filter { seen[region, default: []].insert($0).inserted }, as: region, demanded: demanded)
        }
        for (region, content) in caller.memory where region.isGlobal && content.isSecret {
            var copy = content
            for offset in copy.cells.keys { copy.cells[offset]?.places = [] }
            copy.rest?.places = []
            state.memory[region] = copy
        }
    }

    private func isKept(_ value: `Object Code`.Value) -> Bool {
        value.isGlobal || (!value.places.isEmpty && value.places.allSatisfy(leads))
    }

    private func named(_ value: `Object Code`.Value, _ region: `Object Code`.Region) -> `Object Code`.Value {
        var named =
            value.places.isEmpty || isKept(value)
            ? `Object Code`.Value(isLost: value.isLost, places: value.places)
            : `Object Code`.Value(places: [`Object Code`.Place(region: region, offset: 0, isExact: true)])
        named.secretBytes = value.secretBytes
        return named
    }

    private func matters(_ value: `Object Code`.Value, in region: `Object Code`.Region) -> Bool {
        value.isSecret || value.isLost || value.places.contains { interesting.contains($0.region) || leads($0) }
            || (region == .frame && !value.places.isEmpty)
    }

    private mutating func pass(
        _ places: [`Object Code`.Place],
        as region: `Object Code`.Region,
        demanded: `Object Code`.Flow.Demand
    ) -> [(region: `Object Code`.Region, places: [`Object Code`.Place])] {
        var copy = state.memory[region] ?? `Object Code`.Content()
        var further: [(region: `Object Code`.Region, places: [`Object Code`.Place])] = []
        func passed(_ value: `Object Code`.Value, at offset: Int64) -> `Object Code`.Value {
            let below = region.loaded(at: offset)
            if !value.places.isEmpty, !isKept(value) { further.append((below, value.places)) }
            return named(value, below)
        }
        for place in places {
            for span in demanded.spans[region] ?? [] { demands.append((place.moved(by: span.from), span.width)) }
            guard let content = caller.memory[place.region], region == .frame || interesting.contains(place.region) else { continue }
            for (offset, value) in content.cells where matters(value, in: region) {
                if place.isExact {
                    if place.region == .frame, region != .frame, offset < place.offset & ~7 { continue }
                    let at = offset &- place.offset & ~7
                    guard demanded.contains(region, at) else { continue }
                    var value = passed(value, at: at)
                    if place.offset & 7 != 0 { value.isSecret = value.isSecret }
                    copy.cells[at] = copy.cells[at]?.joined(value) ?? value
                } else {
                    let first = max(offset &- place.until &+ 1, place.first &- place.offset)
                    guard let from = demanded.first(region, from: first, through: offset &- place.offset &+ 7) else { continue }
                    copy.spread(passed(value, at: `Object Code`.Place.lowest), from: from)
                }
            }
            if let rest = content.rest, matters(rest, in: region) {
                let first = place.isExact ? content.from &- place.offset : max(content.from &- place.until &+ 1, place.first &- place.offset)
                guard let from = demanded.first(region, from: first, through: .max) else { continue }
                copy.spread(passed(rest, at: `Object Code`.Place.lowest), from: from)
            }
        }
        if !copy.cells.isEmpty || copy.rest != nil { state.memory[region] = copy.covered }
        return further
    }
}

extension `Object Code`.Flow.Passed {
    private func original(_ place: `Object Code`.Place, from address: UInt64) -> [`Object Code`.Place] {
        func moved(_ held: `Object Code`.Place) -> `Object Code`.Place {
            if !place.isExact, place.offset < 0, held.offset >= `Object Code`.Place.elements { return held.movedBack }
            let copy = held.moved(by: place.offset)
            return place.isExact ? copy : copy.moved(within: place.reach)
        }
        switch place.region.kind {
        case .frame: return []
        case .entry(let location): return caller[location].places.map(moved)

        case .allocation(let site, _), .earlier(let site):
            var copy = place
            copy.region = .allocation(site, from: address)
            return [copy]

        case .section, .code, .symbol: return [place]

        case .loaded(let parent, let offset):
            let held = origins.held[place.region] ?? origin(of: place.region, at: offset, in: parent, from: address)
            origins.held[place.region] = held
            return held.places.map(moved) + held.further
        }
    }

    private func origin(
        of region: `Object Code`.Region,
        at offset: Int64,
        in parent: `Object Code`.Region,
        from address: UInt64
    ) -> (places: [`Object Code`.Place], further: [`Object Code`.Place]) {
        let places = words(at: offset, of: parent, from: address).flatMap { caller.read($0, width: 8).places }
        return (places, region.isDeepest ? further(from: places) : [])
    }

    private func further(from places: [`Object Code`.Place]) -> [`Object Code`.Place] {
        let regions = Set(places.map({ $0.region }))
        return caller.reach(`Object Code`.Value(places: places)).places.filter { !regions.contains($0.region) }
    }

    private func words(at offset: Int64, of parent: `Object Code`.Region, from address: UInt64) -> [`Object Code`.Place] {
        let isExact = offset != `Object Code`.Place.lowest
        guard parent == .frame else {
            return original(`Object Code`.Place(region: parent, offset: isExact ? offset : 0, isExact: isExact), from: address)
        }
        return [stack].compactMap({ $0 }).map { `Object Code`.Place(region: .frame, offset: $0 &+ (isExact ? offset : 0), isExact: isExact) }
    }

    private func isKept(_ place: `Object Code`.Place, from address: UInt64) -> Bool {
        guard case .loaded(let parent, let offset) = place.region.kind, state.memory[parent]?.holds(offset) != true else { return false }
        return words(at: offset, of: parent, from: address).contains { caller.read($0, width: 8).isSecret }
    }

    func returned(_ value: `Object Code`.Value, from address: UInt64) -> `Object Code`.Value {
        var copy = `Object Code`.Value(isLost: value.isLost, constant: value.constant, limit: value.limit)
        copy.secretBytes = value.secretBytes
        for place in value.places {
            if isKept(place, from: address) { copy.isSecret = true }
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
        for target in targets where target.region.isWritable {
            var merged = state.memory[target.region] ?? `Object Code`.Content()
            for (offset, value) in cells {
                let moved = target.moved(by: offset)
                guard moved.isExact else {
                    merged.spread(value, over: moved, width: 8, in: target.region)
                    continue
                }
                if target.region == .frame, target.offset < 0, moved.offset >= 0 { continue }
                let place = moved.offset & ~7
                if merged.isSaved(place, in: target.region) { continue }
                var value = value
                if moved.offset != place { value.isSecret = value.isSecret }
                merged.cells[place] = isReplaced ? value : merged.cells[place]?.joined(value) ?? value
            }
            if let rest {
                let from = max(content.from &+ target.offset, target.first)
                if isReplaced, target.isExact, from <= merged.from, self.state.memory[region]?.rest != nil, let held = merged.rest {
                    merged.replace(held, by: rest, from: from)
                } else {
                    merged.spread(rest, from: from)
                }
            }
            state.memory[target.region] = merged
        }
    }
}
