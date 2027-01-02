import Standard_Library_Extensions

extension `Object Code`.Flow {
    internal struct Pass {
        let flow: `Object Code`.Flow
        let key: Key
        let body: `Object Code`.Program.Body
        let depth: Int
        let image: `Object Code`.Image
        let isARM: Bool
        var state: `Object Code`.State
        var thrown: `Object Code`.State?
        var result = Summary()
        var compared: (location: `Object Code`.Location, limit: Int64)?
        var isZero: `Object Code`.Location?
        var zero: UInt64?
        var isLeaving = false
        var ordered: (left: `Object Code`.Location, right: `Object Code`.Location)?
        var refined: [UInt64: (location: `Object Code`.Location, condition: `Object Code`.Condition, limit: Int64, isLoop: Bool)] = [:]

        init(flow: `Object Code`.Flow, key: Key, body: `Object Code`.Program.Body, depth: Int) {
            self.flow = flow
            self.key = key
            self.body = body
            self.depth = depth
            image = flow.program.image(of: key.entry)
            isARM = image.isARM
            state = key.state
        }
    }
}

extension `Object Code`.Flow.Pass {
    mutating func run() -> `Object Code`.Flow.Summary {
        var entry = key.state
        entry[`Object Code`.Call.Convention.stack(isARM: isARM)] = `Object Code`.Value(
            `Object Code`.Place(region: .frame, offset: 0, isExact: true)
        )
        if body.isAsync { enter(&entry) }
        let first = Point(address: key.entry.address, isThrown: false)
        var states: [Point: `Object Code`.State] = [first: entry]
        let loops = flow.program.loops(key.entry, body)
        var starts: [Point: `Object Code`.State] = [:]
        var local = 0
        defer { flow.drop(local, of: key.entry) }
        var pending: Set<Point> = [first]
        if !body.isComplete { report(.unknown(.instruction), at: key.entry.address) }
        while let start = pending.min(), let held = states[start], var rest = body.tails[start.address] {
            pending.remove(start)
            state = held
            thrown = nil
            compared = nil
            isZero = nil
            ordered = nil
            var isLive = true
            while isLive, flow.steps < flow.limit, !flow.isFull, let instruction = rest.popFirst() {
                flow.steps += 1
                apply(instruction)
                refined = [:]
                zero = nil
                let successors = follow(instruction, loops: loops)
                isLive = successors == [instruction.next] && !body.leaders.contains(instruction.next)
                var exits: [(successor: UInt64, state: `Object Code`.State, isThrown: Bool)] = []
                if let other = thrown {
                    exits = successors.map { ($0, other, true) }
                    thrown = nil
                }
                if !isLive {
                    for successor in successors {
                        guard let next = successors.count == 2 ? refine(for: successor, from: state) : state else { continue }
                        exits.append((successor, next, start.isThrown || body.isThrowing && next.throwing(isARM: isARM) == true))
                    }
                }
                for (successor, exit, isThrown) in exits where body.tails[successor] != nil {
                    var next = exit
                    let point = Point(address: successor, isThrown: isThrown)
                    if let loop = loops[successor] {
                        if !loop.members.contains(instruction.address), starts[point]?.join(next, limits: body.limits) == nil { starts[point] = next }
                        if let start = starts[point] { next = loop.bounded(next, from: start) }
                    }
                    if states[point]?.join(next, limits: body.limits) ?? true {
                        if states[point] == nil {
                            states[point] = next
                            local &+= next.size
                            flow.hold(next.size, of: key.entry, named: body.function.name)
                        }
                        pending.insert(point)
                    }
                }
            }
        }
        if flow.steps >= flow.limit { report(.unknown(.depth), at: key.entry.address) }
        return result
    }

    mutating func report(_ kind: `Object Code`.Secret.Finding.Kind, at address: UInt64) {
        result.findings.insert(`Object Code`.Flow.Site(kind: kind, function: key.entry, name: body.function.name, address: address))
    }

    private func refine(for successor: UInt64, from state: `Object Code`.State) -> `Object Code`.State? {
        if let isZero, let zero, let isNone = state[isZero].isNone(error: error), isNone != (successor == zero) { return nil }
        var state = state
        if let isZero, let zero, successor != zero, state[isZero].constant == nil { state[isZero].displacement = max(state[isZero].displacement, 1) }
        guard let (location, condition, limit, isLoop) = refined[successor], state[location].constant == nil else { return state }
        var next = state
        if let least = condition.least(against: limit), (0...`Object Code`.Bound.largest).contains(least) {
            if next[location].bound != nil { next[location].least = max(next[location].least ?? least, least) }
            if let symbol = next[location].symbol { next.raise(symbol, to: least) }
        }
        guard let bound = condition.bound(against: limit, isLoop: isLoop), bound > 0, bound <= `Object Code`.Bound.largest else {
            return next
        }
        next[location].limit = min(next[location].limit ?? bound, bound)
        return next
    }

    private mutating func apply(_ instruction: `Object Code`.Instruction) {
        for mark in image.marks[instruction.address] ?? [] { apply(mark, at: instruction.address) }
        for effect in instruction.effects { apply(effect, at: instruction.address) }
    }

    private var error: `Object Code`.Location { `Object Code`.Call.Convention.error(isARM: isARM) }

    private mutating func rejoin() {
        if let other = thrown { _ = state.join(other) }
        thrown = nil
    }

    mutating func leave() {
        leave(from: state)
        if let other = thrown { leave(from: other) }
        thrown = nil
    }

    private mutating func leave(from given: `Object Code`.State) {
        var state = given
        if body.isAsync { state.memory[.entry(context)] = nil }
        let isThrown = body.isAsync ? false : state.throwing(isARM: isARM)
        let exit = state.trimmed(to: body.results(isARM: isARM))
        if isThrown != true { result.exit = exit.joined(after: result.exit) }
        if isThrown != false { result.thrown = exit.joined(after: result.thrown) }
    }

    private mutating func follow(
        _ instruction: `Object Code`.Instruction,
        loops: [UInt64: `Object Code`.Program.Body.Loop]
    ) -> [UInt64] {
        switch instruction.control {
        case .next: return [instruction.next]

        case .jump(let target):
            if let address = body.inside(target), address != body.function.start || resumption(isOutside: false) == nil { return [address] }
            return depart(at: instruction.address, isOutside: isOutside(target)) { $0.call(target, at: instruction.address, isTail: true) }

        case .branch(let target, let conditions, let condition):
            let inside = body.inside(target)
            if conditions.contains(where: { state[$0].isSecret }), !body.isGuard(inside), !body.isGuard(instruction.next) {
                let isTrap = (inside.map(body.endsInTrap) ?? false) || body.endsInTrap(from: instruction.next)
                report(isTrap ? .trap : .branch, at: instruction.address)
            }
            if let inside {
                if let isZero, let condition, condition == .equal || condition == .different {
                    let successor = condition == .equal ? inside : instruction.next
                    refined[successor] = (isZero, .equal, 0, false)
                    zero = inside == instruction.next ? nil : successor
                } else if let compared, let condition {
                    for (successor, kept) in [(inside, condition), (instruction.next, condition.opposite)] {
                        let isLoop = loops[successor]?.members.contains(instruction.address) == true
                        refined[successor] = (compared.location, kept, compared.limit, isLoop)
                    }
                }
                return [instruction.next, inside]
            }
            let held = state
            if resumption(isOutside: isOutside(target)) != nil { lose(at: instruction.address) }
            if call(target, at: instruction.address, isTail: true) { leave() }
            state = held
            thrown = nil
            return [instruction.next]

        case .call(let target): return call(target, at: instruction.address, isTail: false) ? [instruction.next] : []

        case .callValue(let location):
            return call(state[location], at: instruction.address, isTail: false) ? [instruction.next] : []

        case .jumpValue(let location):
            let value = state[location]
            if value.isSecret { report(.branch, at: instruction.address) }
            let isTable = value.places.contains { !$0.isExact && $0.region.isGlobal }
            if isTable { return body.landings(from: instruction.address, isARM: isARM) }
            if body.isAsync, value.places == [link(at: 8)] {
                leave()
                return []
            }
            return depart(at: instruction.address, isOutside: isOutside(value)) { $0.call(value, at: instruction.address, isTail: true) }

        case .end:
            leave()
            return []

        case .trap: return []
        }
    }
}

extension `Object Code`.Flow.Pass {
    private func place(of target: `Object Code`.Target) -> `Object Code`.Place {
        let resolved = flow.program.resolve(target, from: key.entry)
        return `Object Code`.Place(region: resolved.region, offset: resolved.offset, isExact: true)
    }

    private func value(of address: `Object Code`.Address) -> `Object Code`.Value { state.places(of: address, resolve: place) }

    private mutating func name(_ location: `Object Code`.Location, at address: UInt64) {
        let value = state[location]
        guard value.symbol == nil, value.constant == nil, value.places.isEmpty, value.limit != nil else { return }
        let symbol = `Object Code`.Symbol(address: address, location: location)
        state.forget(symbol)
        state[location].symbol = symbol
    }

    private mutating func address(_ into: `Object Code`.Location, _ source: `Object Code`.Address, at address: UInt64) {
        if source.scale == 1, let base = source.base, let index = source.index { nameOffset(base, index, at: address) }
        state[into] = value(of: source)
    }

    private mutating func nameOffset(_ left: `Object Code`.Location, _ right: `Object Code`.Location, at address: UInt64) {
        guard state[left].room == nil, state[right].room == nil else { return }
        if !state[left].places.isEmpty { name(right, at: address) }
        if !state[right].places.isEmpty { name(left, at: address) }
    }

    private mutating func add(
        _ into: `Object Code`.Location,
        _ left: `Object Code`.Location,
        _ right: `Object Code`.Location,
        at address: UInt64
    ) {
        nameOffset(left, right, at: address)
        let zero = [(left, right), (right, left)].first { index, base in
            state[index].constant == 0 && state[index].places.isEmpty && !state[base].places.isEmpty
                && state[base].places.allSatisfy { $0.isExact && $0.symbol == nil }
        }?.0
        let symbol = zero.map { `Object Code`.Symbol(address: address, location: $0) }
        if let zero, let symbol {
            state.forget(symbol)
            state[zero].symbol = symbol
        }
        var value = `Object Code`.State.sum(state[left], state[right])
        if let symbol { value.places = value.places.map { $0.named(symbol, within: 1) } }
        state[into] = value
    }

    private mutating func difference(_ left: `Object Code`.Location, _ right: `Object Code`.Location, at address: UInt64) -> `Object Code`.Value {
        let taken = state[right]
        var floor: `Object Code`.Room?
        if taken.constant == nil, taken.places.isEmpty, state[left].room == nil, let bound = taken.bound, bound <= `Object Code`.Bound.largest {
            name(left, at: address)
            floor = state[left].symbol.map { `Object Code`.Room(symbol: $0, most: bound - 1) }
        }
        var value = `Object Code`.State.difference(state[left], state[right])
        if let floor { value.floor = floor }
        return value
    }

    private func inverted(_ value: `Object Code`.Value) -> `Object Code`.Value {
        var inverted = `Object Code`.Value(isSecret: value.isSecret)
        inverted.floor = value.room.map { `Object Code`.Room(symbol: $0.symbol, most: $0.most + 1) }
        return inverted
    }

    private mutating func select(
        _ into: `Object Code`.Location,
        _ from: `Object Code`.Location,
        or other: `Object Code`.Location,
        when condition: `Object Code`.Condition?,
        at address: UInt64
    ) {
        let isSecret = state[.flags].isSecret
        let (held, given) = (refined(other, when: condition?.opposite), refined(from, when: condition))
        let isSmaller: Bool =
            switch condition {
            case .below, .atMost: isOrdered(from, before: other)
            case .above, .atLeast: isOrdered(other, before: from)
            default: false
            }
        let bounded = [state[other], state[from]].filter { $0.places.isEmpty && $0.bound != nil }
        guard isSmaller, !bounded.isEmpty else {
            var value = (other == into ? held.joined(given) : given.joined(held)).secret(isSecret)
            if value.constant == nil, let bound = held.bound, let limit = given.bound { value.limit = max(bound, limit) }
            state[into] = value
            return
        }
        var value = `Object Code`.Value(isSecret: held.isSecret || given.isSecret || isSecret)
        value.limit = bounded.lazy.compactMap({ $0.bound }).min()
        value.room = bounded.lazy.compactMap({ $0.room }).first
        if let cap = [other, from].first(where: { state[$0].constant != nil }), let most = state[cap].constant {
            let capped = cap == other ? from : other
            if capped != into, state[capped].constant == nil, state[capped].places.isEmpty {
                if state[capped].symbol == nil {
                    let symbol = `Object Code`.Symbol(address: address, location: capped)
                    state.forget(symbol)
                    state[capped].symbol = symbol
                }
                value.capped = state[capped].symbol.map { `Object Code`.Room(symbol: $0, most: most) }
            }
        }
        state[into] = value
    }

    private func isOrdered(_ left: `Object Code`.Location, before right: `Object Code`.Location) -> Bool {
        if let ordered { return ordered.left == left && ordered.right == right }
        return compared.map { $0.location == left && state[right].constant == $0.limit } ?? false
    }

    private func refined(_ location: `Object Code`.Location, when condition: `Object Code`.Condition?) -> `Object Code`.Value {
        let value = state[location]
        guard value.constant == nil, let compared, compared.location == location,
            let bound = condition?.bound(against: compared.limit, isLoop: false), bound > 0, bound <= `Object Code`.Bound.largest
        else { return value }
        return `Object Code`.Value(isSecret: value.isSecret, limit: min(value.limit ?? bound, bound))
    }

    private mutating func apply(_ mark: `Object Code`.Secret.Mark, at address: UInt64) {
        let location = `Object Code`.Location.general(mark.register)
        if mark.isRelease {
            let wasSecret = mark.isWord ? state[location].isSecret : reachesSecret(state[location])
            if wasSecret { report(.release, at: address) }
        }
        if mark.isWord {
            state[location].isSecret = !mark.isRelease
        } else {
            if state[location].places.isEmpty { report(.unknown(.pointer), at: address) }
            for place in mark.count.map({ state[.general($0)].places }) ?? [] where place.region.isGiven && !place.region.isMixed && !place.region.isDeepest { state.settle(place.region) }
            let count = mark.isRelease ? nil : mark.count.flatMap { state[.general($0)].bound }
            for place in state[location].places {
                if let count, place.isExact, (1...`Object Code`.State.counted).contains(count) {
                    state.mark(place, count: count - 1)
                } else {
                    state.expose(place, isSecret: !mark.isRelease)
                }
            }
        }
    }

    func demand(_ place: `Object Code`.Place, width: Int64) {
        flow.demands[key.entry, default: `Object Code`.Flow.Demand()].insert(place, width: width)
    }

    func reachesSecret(_ value: `Object Code`.Value) -> Bool {
        let reached = state.reach(value)
        for place in reached.places { demand(`Object Code`.Place(region: place.region, offset: place.offset, isExact: false), width: 8) }
        return reached.isSecret
    }

    private func isSecret(_ locations: [`Object Code`.Location]) -> Bool { locations.contains { state[$0].isSecret } }

    private func masked(_ from: [`Object Code`.Location]) -> `Object Code`.Value {
        var value = `Object Code`.Value(isSecret: isSecret(from), isLost: from.contains { state[$0].isLost })
        for location in from { for place in state[location].places { value.insert(place) } }
        return value
    }

    private func raised(_ from: `Object Code`.Location, settingBits bits: Int64) -> `Object Code`.Value {
        let value = state[from]
        let alignment = `Object Code`.Call.Convention.alignment
        guard (1..<alignment).contains(bits), value.places.count == 1, let place = value.places.first, place.isExact, place.region == .frame else {
            return masked([from])
        }
        let low = (place.offset &+ (isARM ? 0 : 8)) & (alignment &- 1)
        return `Object Code`.State.offset(value, by: (low | bits) &- low)
    }

    private mutating func apply(_ effect: `Object Code`.Effect, at address: UInt64) {
        if let location = compared?.location, effect.writes.contains(location) || effect.writes.contains(.flags) { compared = nil }
        if let location = isZero, effect.writes.contains(location) || effect.writes.contains(.flags) { isZero = nil }
        if let held = ordered, effect.writes.contains(.flags) || effect.writes.contains(held.left) || effect.writes.contains(held.right) {
            if case .select = effect {} else { ordered = nil }
        }
        switch effect {
        case .constant(let into, let value): state[into] = `Object Code`.Value(constant: value)
        case .move(let into, let from): state[into] = state[from]
        case .offset(let into, let from, let distance): state[into] = `Object Code`.State.offset(state[from], by: distance)

        case .mask(let into, let from): state[into] = masked(from)
        case .set(let into, let from, let bits): state[into] = raised(from, settingBits: bits)

        case .common(let into, let from, let mask):
            var value = masked(from)
            let bound = from.reduce(Int64?.none) { least, location in state[location].bound.map { min($0, least ?? $0) } ?? least }
            if value.places.isEmpty, !value.isLost, let bound {
                let step = 0 &- mask
                value.limit = step > 0 && step & (step - 1) == 0 ? (bound - 1) & mask + 1 : bound
            }
            state[into] = value

        case .sum(let into, let left, let right): add(into, left, right, at: address)

        case .difference(let into, let left, let right):
            if let constant = state[left].constant, state[right].constant == nil, (0..<`Object Code`.Bound.largest).contains(constant),
                state[right].bound.map({ $0 <= constant + 1 }) ?? false
            {
                name(right, at: address)
                if state[right].symbol != nil {
                    state[into] = `Object Code`.State.rest(constant, state[right], secret: isSecret([left, right]))
                    return
                }
            }
            state[into] = difference(left, right, at: address)

        case .flip(let into, let from, let mask):
            if state[from].constant == nil, state[from].bound.map({ $0 <= mask + 1 }) ?? false {
                name(from, at: address)
                if state[from].symbol != nil {
                    state[into] = `Object Code`.State.rest(mask, state[from], secret: isSecret([from]))
                    return
                }
            }
            state[into] = `Object Code`.Value(isSecret: isSecret([from]))

        case .invert(let into, let from): state[into] = inverted(state[from])

        case .select(let into, let from, let other, let condition): select(into, from, or: other, when: condition, at: address)

        case .mix(let into, let from):
            state[into] = `Object Code`.Value(isSecret: isSecret(from))

        case .narrow(let into, let from):
            var value = state[from]
            value.secretBytes &= 0x0F
            if value.bound == nil { value.least = nil }
            value.floor = nil
            value.places = []
            value.isLost = false
            if let constant = value.constant, constant < 0 || constant > 0xFFFF_FFFF { value.constant = nil }
            state[into] = value

        case .byte(let into, let from):
            let held = state[from]
            let isWhole = held.constant.map { $0 >= 0 && $0 < 256 } ?? true
            state[into] = `Object Code`.Value(
                isSecret: held.isSecretBelow,
                constant: isWhole ? held.constant : nil,
                limit: min(held.limit ?? 256, 256)
            )

        case .insert(let into, let from):
            let held = state[into]
            let value = state[from]
            let isSecret = held.isSecret || value.isSecret
            var inserted = `Object Code`.Value(isSecret: isSecret)
            if isSecret, !value.isSecretBelow { inserted.secretBytes &= ~1 }
            state[into] = inserted

        case .scale(let into, let from, let factor): state[into] = `Object Code`.State.scaled(state[from], by: factor)

        case .shrink(let into, let from, let distance): state[into] = `Object Code`.State.shrunk(state[from], by: distance)

        case .extent(let into, let from, let size): state[into] = `Object Code`.State.extent(state[from], of: size)

        case .extend(let into, let from, let width, let isSigned):
            state[into] = `Object Code`.State.extended(state[from], width: width, isSigned: isSigned)

        case .bound(let into, let limit):
            guard state[into].constant == nil else { return }
            state[into].limit = min(state[into].limit ?? limit, limit)
            if limit <= `Object Code`.Bound.largest {
                if state[into].places.allSatisfy({ $0.region.isLoaded || $0 == $0.movedBack }) { (state[into].places, state[into].isLost) = ([], false) }
                name(into, at: address)
            }

        case .compare(let location, let limit): compared = (location, limit)
        case .test(let location): isZero = location

        case .order(let location, let other):
            ordered = (location, other)
            if let limit = state[other].constant { compared = (location, limit) }

        case .choose(let into, let from, let conditions):
            let value = from.reduce(`Object Code`.Value?.none) { $0?.joined(state[$1]) ?? state[$1] }
            if let value { state[into] = value.secret(isSecret(conditions)) }

        case .address(let into, let source): self.address(into, source, at: address)
        case .load(let into, let place, let width): load(into, value(of: place), width: width, at: address)
        case .store(let from, let place, let width): store(from, value(of: place), width: width, at: address)
        case .time(let inputs): if isSecret(inputs) { report(.time, at: address) }
        case .unknown(let inputs): if isSecret(inputs) { report(.unknown(.instruction), at: address) }
        }
    }

    private mutating func load(_ into: [`Object Code`.Location], _ source: `Object Code`.Value, width: Int, at address: UInt64) {
        if source.isSecret { report(.address, at: address) }
        if source.places.isEmpty, state.memory.values.contains(where: { $0.isSecret }) { report(.unknown(.pointer), at: address) }
        let word = into.count > 1 ? 8 : width
        let held = into.indices.map { index -> `Object Code`.Value in
            var value: `Object Code`.Value?
            for place in source.places {
                let read = read(place.moved(by: Int64(index &* 8)), width: word)
                value = value?.joined(read) ?? read
            }
            return (value ?? .open).secret(source.isSecret)
        }
        if held.contains(where: { !$0.isSecret }), source.places.contains(where: { isHidden(behind: $0.region) }) {
            report(.unknown(.pointer), at: address)
        }
        for (location, value) in zip(into, held) {
            state[location] = value
            let limit = Int64(1) << Int64(8 &* width)
            if width < 4, value.constant == nil { state[location].limit = min(value.limit ?? limit, limit) }
        }
    }

    private func isHidden(behind region: `Object Code`.Region) -> Bool {
        region.isResult && state.memory.contains { $0.key.isGiven && !$0.key.isResult && $0.value.isSecret }
    }

    private mutating func read(_ place: `Object Code`.Place, width: Int) -> `Object Code`.Value {
        demand(place, width: Int64(width))
        if place.isExact, width == 8, let entry = flow.program.address(of: place.region, offset: place.offset),
            let relocation = flow.program.image(of: entry).relocations[entry.address]
        {
            let resolved = flow.program.resolve(relocation.target, from: entry)
            return `Object Code`.Value(`Object Code`.Place(region: resolved.region, offset: resolved.offset, isExact: true))
        }
        if width == 8, isGiven(place) { return `Object Code`.Value(`Object Code`.Place(region: .frame.loaded(at: place.offset), offset: 0, isExact: true)) }
        var value = state.read(place, width: width)
        if place.isExact, width == 8, flow.program.isNumber(at: place.region, offset: place.offset) {
            value.places.removeAll { $0.region == place.region.loaded(at: place.offset) }
        }
        return value
    }

    private func isGiven(_ place: `Object Code`.Place) -> Bool {
        depth == 0 && place.isExact && place.region == .frame && place.offset >= (isARM ? 0 : 8) && state.memory[.frame]?.holds(place.offset & ~7) != true
    }

    private mutating func store(_ from: [`Object Code`.Location], _ target: `Object Code`.Value, width: Int, at address: UInt64) {
        if target.isSecret { report(.address, at: address) }
        let word = from.count > 1 ? 8 : width
        let isEndless = target.places.contains(where: { $0.isEndless })
        for (index, location) in from.enumerated() {
            let value = state[location]
            if value.isSecret, target.places.isEmpty { report(.unknown(.pointer), at: address) }
            if value.isSecret, isEndless { report(.unknown(.extent), at: address) }
            for place in target.places {
                state.write(value, to: place.moved(by: Int64(index &* 8)), width: word, isAlone: target.places.count == 1)
            }
        }
    }
}

extension `Object Code`.Flow.Pass {
    mutating func call(_ target: `Object Code`.Target, at address: UInt64, isTail: Bool) -> Bool {
        let resolved = flow.program.resolve(target, from: key.entry)
        if case .symbol(let name) = resolved.region.kind { return external(name, at: address) }
        return call(flow.program.callee(at: resolved.region, offset: resolved.offset), at: address, isTail: isTail)
    }

    mutating func call(_ value: `Object Code`.Value, at address: UInt64, isTail: Bool) -> Bool {
        if value.isSecret { report(.branch, at: address) }
        let candidates = value.places.compactMap(candidate)
        guard !candidates.isEmpty, !isCopyingSecret(value), candidates.count == value.places.count, candidates.count <= Self.candidates else {
            result.given.formUnion(value.places.filter { $0.region.isFromCaller })
            return unfollowed(.unknown(.indirect), at: address)
        }
        let held = state
        var (returned, failed): (`Object Code`.State?, `Object Code`.State?)
        for candidate in candidates {
            state = held
            let isReturning =
                switch candidate {
                case .external(let name): external(name, at: address)
                case .followed(let entry, let body): call((entry, body), at: address, isTail: isTail)
                }
            guard isReturning else { continue }
            returned = state.joined(after: returned)
            if let thrown { failed = thrown.joined(after: failed) }
            thrown = nil
        }
        guard let returned else { return false }
        (state, thrown) = (returned, failed)
        return true
    }

    private static var candidates: Int { 4 }

    private enum Candidate {
        case external(String)
        case followed(`Object Code`.Program.Entry, `Object Code`.Program.Body)
    }

    private func isCopyingSecret(_ callee: `Object Code`.Value) -> Bool {
        let given = `Object Code`.Call.Convention.leading(isARM: isARM)
        return callee.places.contains { $0.region.witness.map { $0 != `Object Code`.Region.destroyer } ?? false }
            && [given.first, given.second].contains { state.holdsSecret(at: state[$0]) }
    }

    private func candidate(_ place: `Object Code`.Place) -> Candidate? {
        guard place.isExact else { return nil }
        if place.offset == 0, let witness = place.region.witness { return .external(witness) }
        if case .symbol(let name) = place.region.kind, place.offset == 0 { return .external(name) }
        return flow.program.callee(at: place.region, offset: place.offset).map { .followed($0.entry, $0.body) }
    }

    private var arguments: [`Object Code`.Location] { `Object Code`.Call.Convention.passed(isARM: isARM) }

    private mutating func clobber() {
        for location in `Object Code`.Call.Convention.clobbered(isARM: isARM) { state[location] = .open }
    }

    private mutating func unfollowed(_ kind: `Object Code`.Secret.Finding.Kind, at address: UInt64) -> Bool {
        let given = arguments.contains { reachesSecret(state[$0]) }
        if given { report(kind, at: address) }
        clobber()
        let results = isLeaving ? body.results(isARM: isARM) : `Object Code`.Call.Convention.results(isARM: isARM)
        for location in results {
            if given {
                state[location].isSecret = true
            } else if location.isGeneral, location != error {
                state[location] = self.result(in: location, of: address)
            }
        }
        return true
    }

    private func result(in location: `Object Code`.Location, of address: UInt64) -> `Object Code`.Value {
        let site = Int64(bitPattern: address) &* Int64(`Object Code`.Location.all.count) &+ Int64(location.index)
        return `Object Code`.Value(`Object Code`.Place(region: .result.loaded(at: site &* 8), offset: 0, isExact: true))
    }

    private mutating func external(_ symbol: String, at address: UInt64) -> Bool {
        let given = `Object Code`.Call.Convention.leading(isARM: isARM)
        let (first, second, third) = (state[given.first], state[given.second], state[given.third])
        let result = `Object Code`.Location.general(0)
        let other = `Object Code`.Location.general(isARM ? 1 : 2)
        switch `Object Code`.Secret.Callee(symbol) {
        case .stops: return false

        case .harmless:
            let isCustom = symbol.range(of: "_x") != nil
            if !isCustom { clobber() }

        case .metadata:
            clobber()
            state[result] = `Object Code`.Value(`Object Code`.Place(region: .metadata, offset: 0, isExact: true))

        case .first:
            clobber()
            state[result] = first

        case .second:
            clobber()
            state[result] = second

        case .allocation:
            clobber()
            let fresh = `Object Code`.Place(region: .allocation(address), offset: 0, isExact: true)
            state.renew(fresh.region)
            state[result] = `Object Code`.Value(fresh)
            state[other] = `Object Code`.Value(fresh)

        case .copy(let countsBytes):
            if third.isSecret { report(.time, at: address) }
            if first.places.contains(where: { $0.isEndless }), reachesSecret(second) { report(.unknown(.extent), at: address) }
            copy(second, to: first, count: countsBytes ? third.constant : nil)
            clobber()
            state[result] = first

        case .reallocation:
            state.renew(.allocation(address))
            let fresh = `Object Code`.Value(`Object Code`.Place(region: .allocation(address), offset: 0, isExact: true))
            copy(state[given.first], to: fresh, count: nil)
            clobber()
            state[result] = fresh

        case .comparison:
            let isSecret = reachesSecret(first) || reachesSecret(second)
            if isSecret { report(.time, at: address) }
            clobber()
            state[result].isSecret = isSecret

        case .tag:
            guard !state.holdsSecret(at: first), !third.isSecret else { return unfollowed(.unknown(.call(symbol)), at: address) }
            clobber()

        case .spawn: spawn(symbol, at: address)
        case .unknown: return unfollowed(.unknown(.call(symbol)), at: address)
        }
        return true
    }

    private mutating func spawn(_ symbol: String, at address: UInt64) {
        let task = `Object Code`.Call.Convention.task(isARM: isARM)
        let (captured, result) = (state[task.captures], state[task.result])
        guard let callee = started(state[task.body]) else {
            let isUntraced = captured.places.isEmpty && captured.constant == nil
            let isHeld = state.memory.contains { region, content in content.isSecret && (region.isGlobal || isUntraced) }
            if reachesSecret(captured) || isHeld { report(.unknown(.call(symbol)), at: address) }
            return clobber()
        }
        clobber()
        state[`Object Code`.Call.Convention.leading(isARM: isARM).first] = result
        state[`Object Code`.Call.Convention.receiver(isARM: isARM)] = captured
        _ = call(callee, at: address, isTail: false)
        rejoin()
        clobber()
    }

    private func started(_ record: `Object Code`.Value) -> (entry: `Object Code`.Program.Entry, body: `Object Code`.Program.Body)? {
        guard record.places.count == 1, let place = record.places.first, place.isExact,
            let entry = flow.program.address(of: place.region, offset: place.offset),
            let relocation = flow.program.image(of: entry).relocations[entry.address]
        else { return nil }
        let resolved = flow.program.resolve(relocation.target, from: entry)
        return flow.program.callee(at: resolved.region, offset: resolved.offset)
    }

    private mutating func copy(_ source: `Object Code`.Value, to target: `Object Code`.Value, count: Int64?) {
        let most = `Object Code`.Place.end &- `Object Code`.Place.lowest
        let width = Int64(bitPattern: min(count.map { UInt64(bitPattern: $0) } ?? .max, UInt64(bitPattern: most)))
        for from in source.places {
            demand(from, width: width)
            let content = state.memory[from.region] ?? `Object Code`.Content()
            for into in target.places {
                for (offset, value) in content.cells.sorted(by: { $0.key < $1.key }) where offset > from.offset &- 8 {
                    if from.isExact, offset >= from.offset &+ width { continue }
                    var place = into.moved(by: offset &- from.offset)
                    place.isExact = into.isExact && from.isExact
                    state.write(value, to: place, width: 8, isAlone: false)
                }
                if let rest = content.rest {
                    var place = into.moved(by: max(0, content.from &- from.offset))
                    place.isExact = false
                    state.write(rest, to: place, width: 8, isAlone: false)
                }
            }
        }
    }
}

extension `Object Code`.Flow.Pass {
    private mutating func call(
        _ callee: (entry: `Object Code`.Program.Entry, body: `Object Code`.Program.Body)?,
        at address: UInt64,
        isTail: Bool
    ) -> Bool {
        guard let (entry, body) = callee else { return unfollowed(.unknown(.indirect), at: address) }
        switch `Object Code`.Secret.Callee(body.function.name) {
        case .harmless, .metadata: return external(body.function.name, at: address)
        default: break
        }
        for region in state.memory.keys where region.isAllocated(from: address) { state.renew(region) }
        let inputs = flow.program.inputs(entry, body)
        let arguments = body.passed(isARM: isARM).filter(inputs.contains)
        let stack = state[`Object Code`.Call.Convention.stack(isARM: isARM)].places.first
        let base = stack.flatMap { $0.region == .frame && $0.isExact ? $0.offset &- (isARM || isTail ? 0 : 8) : nil }
        var demanded = flow.demands[entry] ?? `Object Code`.Flow.Demand()
        let leads: (`Object Code`.Place) -> Bool = flow.program.leads(to:)
        var passed = `Object Code`.Flow.Passed(state, arguments: arguments, error: error, demanded: demanded, stack: base, leads: leads)
        var summary = flow.summary(of: flow.key(entry, passed.state), body, depth: depth &+ 1)
        while let current = flow.demands[entry], current != demanded {
            demanded = current
            passed = `Object Code`.Flow.Passed(state, arguments: arguments, error: error, demanded: demanded, stack: base, leads: leads)
            summary = flow.summary(of: flow.key(entry, passed.state), body, depth: depth &+ 1)
        }
        if summary.isCut { return flow.isFull ? false : unfollowed(.unknown(.depth), at: address) }
        for (place, width) in passed.demands { demand(place, width: width) }
        result.findings.formUnion(summary.findings)
        for place in summary.given {
            result.given.formUnion(passed.returned(`Object Code`.Value(place), from: address).places.filter { $0.region.isFromCaller })
        }
        result.lowest = min(result.lowest, summary.lowest)
        let held = state
        let exits = [summary.exit, summary.thrown].compactMap({ $0 })
        for (index, exit) in exits.enumerated() {
            if index > 0 { thrown = state }
            state = held
            finish(exit, of: body, passing: passed, at: address)
            if index > 0, state[error].isNone(error: error) == nil { state[error].least = 1 }
        }
        if let first = thrown { (state, thrown) = (first, state) }
        return !exits.isEmpty
    }

    private mutating func finish(
        _ exit: `Object Code`.State,
        of body: `Object Code`.Program.Body,
        passing passed: `Object Code`.Flow.Passed,
        at address: UInt64
    ) {
        for (region, content) in exit.memory {
            passed.merge(content, of: region, into: &state, from: address)
        }
        let kept = state[error]
        clobber()
        for location in body.results(isARM: isARM) {
            state[location] = passed.returned(exit[location], from: address)
        }
        if exit.throwing(isARM: isARM) == false {
            state[error] = kept
        } else if exit[error].places.contains(where: { $0.region == .entry(error) }) {
            state[error] = state[error].joined(kept)
        }
    }
}

extension `Object Code`.Flow.Pass {
    var context: `Object Code`.Location { `Object Code`.Call.Convention.context(isARM: isARM) }

    private var own: `Object Code`.Place { `Object Code`.Place(region: .entry(context), offset: 0, isExact: true) }

    func link(at offset: Int64) -> `Object Code`.Place {
        `Object Code`.Place(region: own.region.loaded(at: offset), offset: 0, isExact: true)
    }

    func enter(_ entry: inout `Object Code`.State) {
        entry[context] = `Object Code`.Value(own)
        for offset: Int64 in [0, 8] {
            entry.write(`Object Code`.Value(link(at: offset)), to: own.moved(by: offset), width: 8, isAlone: true)
        }
    }

    func isOutside(_ target: `Object Code`.Target) -> Bool {
        if case .symbol = flow.program.resolve(target, from: key.entry).region.kind { true } else { false }
    }

    func isOutside(_ value: `Object Code`.Value) -> Bool {
        if case .symbol? = value.places.first?.region.kind { true } else { false }
    }

    private func start(_ value: `Object Code`.Value) -> UInt64? {
        guard value.places.count == 1, let place = value.places.first, place.isExact,
            let entry = flow.program.address(of: place.region, offset: place.offset), entry.image == key.entry.image,
            body.resumed.contains(where: { $0.start == entry.address })
        else { return nil }
        return entry.address
    }

    private func continuation(of value: `Object Code`.Value) -> (address: UInt64, context: `Object Code`.Value)? {
        guard value.places.count == 1, let place = value.places.first, place.isExact else { return nil }
        return start(state.read(place.moved(by: 8), width: 8)).map { ($0, value) }
    }

    func resumption(isOutside: Bool) -> (address: UInt64, context: `Object Code`.Value)? {
        guard !body.resumed.isEmpty else { return nil }
        if let resumption = continuation(of: state[context]) { return resumption }
        guard isOutside else { return nil }
        let given = `Object Code`.Call.Convention.arguments(isARM: isARM).map { state[$0] }
        return given.lazy.compactMap(start).first.map { ($0, state[context]) } ?? given.lazy.compactMap(continuation).first
    }

    mutating func lose(at address: UInt64) {
        if state.holdsSecret { report(.unknown(.indirect), at: address) }
    }

    mutating func depart(at address: UInt64, isOutside: Bool, calling call: (inout Self) -> Bool) -> [UInt64] {
        let resumption = resumption(isOutside: isOutside)
        let isLost = body.isAsync && resumption == nil && (isOutside || state[context].places != [own])
        isLeaving = true
        defer { isLeaving = false }
        guard call(&self) else { return [] }
        if isLost { lose(at: address) }
        if resumption != nil { rejoin() }
        guard let resumption else {
            leave()
            return []
        }
        state[context] = resumption.context
        state = state.resumed(keeping: body.results(isARM: isARM), context: context)
        state[`Object Code`.Call.Convention.stack(isARM: isARM)] = `Object Code`.Value(
            `Object Code`.Place(region: .frame, offset: 0, isExact: true)
        )
        return [resumption.address]
    }
}
