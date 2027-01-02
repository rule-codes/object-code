extension `Object Code`.Program.Body {
    private typealias Steps = [`Object Code`.Location: Loop.Step]

    func loops(isARM: Bool) -> [UInt64: Loop] {
        let after = Dictionary(uniqueKeysWithValues: instructions.map { ($0.address, successors(of: $0, isARM: isARM)) })
        var before: [UInt64: [UInt64]] = [:]
        for (address, successors) in after { for successor in successors { before[successor, default: []].append(address) } }
        let heads = Self.returns(from: starts, along: after)
        return heads.reduce(into: [:]) { loops, head in
            let (start, ends) = head
            guard !Self.reached(from: starts, along: after, without: start).contains(where: ends.contains) else { return }
            let members = Self.reached(from: Array(ends), along: before, without: start).union([start])
            let ordered = members.sorted()
            let within = Dictionary(
                uniqueKeysWithValues: ordered.compactMap { member in
                    after[member].map { (member, $0.filter { members.contains($0) && $0 != start }) }
                }
            )
            let (steps, held) = steps(from: start, of: members, to: ends, isARM: isARM)
            let exits = ordered.compactMap { tails[$0]?.first }.compactMap { instruction -> Loop.Exit? in
                guard let exit = held[instruction.address], case .branch(let target, _, let condition?) = instruction.control,
                    let staying = after[instruction.address]?.filter(members.contains), staying.count == 1,
                    !Self.reached(from: [start], along: within, without: instruction.address).contains(where: ends.contains)
                else { return nil }
                var kept = inside(target) == staying[0] ? condition : condition.opposite
                var (counter, limit) = (exit.counter, exit.limit)
                if limit == .zero, kept == .below, (steps[counter.from]?.distance ?? 0) > 0 { kept = .different }
                if case .held(let location) = limit, steps[location]?.from != location || steps[location]?.distance != 0 {
                    guard kept == .different, counter.distance == 0, steps[counter.from]?.distance == 0,
                        let stepped = exit.other
                    else { return nil }
                    (counter, limit) = (stepped, .held(counter.from))
                }
                guard limit != .zero || kept == .different else { return nil }
                return Loop.Exit(counter: counter, limit: limit, staying: kept)
            }
            loops[start] = Loop(members: members, steps: steps, exits: exits)
        }
    }

    private func successors(of instruction: `Object Code`.Instruction, isARM: Bool) -> [UInt64] {
        switch instruction.control {
        case .next, .call, .callValue: [instruction.next]
        case .jump(let target): [inside(target)].compactMap({ $0 })
        case .branch(let target, _, _): [instruction.next] + [inside(target)].compactMap({ $0 })
        case .jumpValue: landings(from: instruction.address, isARM: isARM)
        case .end, .trap: []
        }
    }

    private static func reached(from starts: [UInt64], along edges: [UInt64: [UInt64]], without stop: UInt64) -> Set<UInt64> {
        var found = Set(starts).subtracting([stop])
        var pending = Array(found)
        while let address = pending.popLast() {
            for next in edges[address] ?? [] where next != stop && found.insert(next).inserted { pending.append(next) }
        }
        return found
    }

    private static func returns(from starts: [UInt64], along edges: [UInt64: [UInt64]]) -> [UInt64: Set<UInt64>] {
        var returns: [UInt64: Set<UInt64>] = [:]
        var seen: Set<UInt64> = []
        for start in starts where seen.insert(start).inserted {
            var open: Set<UInt64> = [start]
            var path = [(address: start, rest: (edges[start] ?? [])[...])]
            while let last = path.indices.last {
                let address = path[last].address
                guard let next = path[last].rest.popFirst() else {
                    open.remove(address)
                    path.removeLast()
                    continue
                }
                if open.contains(next) {
                    returns[next, default: []].insert(address)
                } else if seen.insert(next).inserted {
                    open.insert(next)
                    path.append((next, (edges[next] ?? [])[...]))
                }
            }
        }
        return returns
    }

    private func steps(
        from start: UInt64,
        of members: Set<UInt64>,
        to ends: Set<UInt64>,
        isARM: Bool
    ) -> (steps: Steps, exits: [UInt64: (counter: Loop.Step, limit: Loop.Limit, other: Loop.Step?)]) {
        let first = Dictionary(uniqueKeysWithValues: `Object Code`.Location.all.map { ($0, Loop.Step(from: $0, distance: 0, isNarrow: false)) })
        var entries: [UInt64: Followed] = [start: Followed(registers: first)]
        var exits: [UInt64: (counter: Loop.Step, limit: Loop.Limit, other: Loop.Step?)] = [:]
        var last: Followed?
        var isStable = false
        while !isStable {
            isStable = true
            last = nil
            exits = [:]
            for instruction in instructions where members.contains(instruction.address) && leaders.contains(instruction.address) {
                guard var held = entries[instruction.address] else { continue }
                var compared: (counter: Loop.Step, limit: Loop.Limit, other: Loop.Step?)?
                for instruction in tails[instruction.address] ?? [] {
                    for effect in instruction.effects { Self.apply(effect, to: &held, compared: &compared, isARM: isARM) }
                    switch instruction.control {
                    case .call, .callValue:
                        for location in `Object Code`.Call.Convention.clobbered(isARM: isARM) { held.registers[location] = nil }
                        held.slots = [:]
                        compared = nil

                    default: break
                    }
                    exits[instruction.address] = compared
                    let next = successors(of: instruction, isARM: isARM)
                    if ends.contains(instruction.address), next.contains(start) { last = last?.agreeing(with: held) ?? held }
                    guard next == [instruction.next], !leaders.contains(instruction.next) else {
                        for address in next where members.contains(address) && address != start {
                            let joined = entries[address]?.agreeing(with: held) ?? held
                            guard joined != entries[address] else { continue }
                            entries[address] = joined
                            isStable = false
                        }
                        break
                    }
                }
            }
        }
        return (last?.registers ?? [:], exits)
    }

    private static func slot(of address: `Object Code`.Address, isARM: Bool) -> `Object Code`.Address? {
        let frames = [`Object Code`.Call.Convention.stack(isARM: isARM), .general(isARM ? 29 : 5)]
        guard address.index == nil, address.target == nil, let base = address.base, frames.contains(base) else { return nil }
        return address
    }

    private static func apply(
        _ effect: `Object Code`.Effect,
        to followed: inout Followed,
        compared: inout (counter: Loop.Step, limit: Loop.Limit, other: Loop.Step?)?,
        isARM: Bool
    ) {
        var held = followed.registers
        var slots = followed.slots
        func moved(_ location: `Object Code`.Location, by distance: Int64) -> Loop.Step? {
            guard var step = held[location] else { return nil }
            step.distance &+= distance
            return step
        }
        func forget(_ slot: `Object Code`.Address, width: Int) {
            slots = slots.filter {
                $0.key.base != slot.base || $0.key.displacement &+ 8 <= slot.displacement || $0.key.displacement >= slot.displacement &+ Int64(width)
            }
        }
        defer { followed = Followed(registers: held, slots: slots) }
        switch effect {
        case .move(let into, let from): held[into] = held[from]

        case .offset(let into, let from, let distance):
            held[into] = moved(from, by: distance)
            if into == `Object Code`.Call.Convention.stack(isARM: isARM) { slots = [:] }

        case .narrow(let into, let from):
            held[into] = held[from]
            held[into]?.isNarrow = true

        case .address(let into, let address):
            if let slot = slot(of: address, isARM: isARM) { forget(slot, width: 8) }
            held[into] = address.index == nil && address.target == nil ? address.base.flatMap { moved($0, by: address.displacement) } : nil

        case .load(let into, let address, let width):
            let found = width == 8 && into.count == 1 ? slot(of: address, isARM: isARM).flatMap { slots[$0] } : nil
            for location in into { held[location] = found }

        case .store(let from, let address, let width):
            guard let slot = slot(of: address, isARM: isARM) else { break }
            forget(slot, width: width)
            if width == 8, from.count == 1, let location = from.first { slots[slot] = held[location] }

        case .select(let into, let from, let other, _):
            held[into] = held[other] == held[from] ? held[from] : nil

        case .choose(let into, let from, _):
            let steps = Set(from.map { held[$0] })
            held[into] = steps.count == 1 ? steps.first.flatMap({ $0 }) : nil

        case .compare(let location, let limit): compared = held[location].map { ($0, .constant(limit), nil) }

        case .test(let location): compared = held[location].map { ($0, .zero, nil) }

        case .order(let location, let other):
            compared = held[location].flatMap { step in
                held[other].map { (step, .held($0.from), $0) }
            }

        default:
            if effect.writes.contains(.flags) { compared = nil }
            for location in effect.writes {
                held[location] = nil
                if location == `Object Code`.Call.Convention.stack(isARM: isARM) { slots = [:] }
            }
        }
        held[.zero] = nil
    }
}
