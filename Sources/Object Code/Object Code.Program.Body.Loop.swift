extension `Object Code`.Program.Body {
    internal struct Loop {
        let members: Set<UInt64>
        let steps: [`Object Code`.Location: Step]
        let exits: [Exit]
    }
}

extension `Object Code`.Program.Body.Loop {
    func turns(from entry: `Object Code`.State) -> Int64? {
        exits.lazy.compactMap { exit -> Int64? in
            guard let step = steps[exit.counter.from], step.distance != 0 else { return nil }
            let limit: Int64
            var staying = exit.staying
            var isAssumed = false
            switch exit.limit {
            case .zero: return Self.countdown(entry[exit.counter.from], by: step.distance, at: exit.counter.distance)

            case .constant(let constant):
                limit = constant
                if entry[exit.counter.from].constant == nil, step.distance > 0, staying == .different {
                    isAssumed = true
                    staying = .below
                }

            case .held(let location):
                if let constant = entry[location].constant {
                    limit = constant
                } else {
                    guard let most = Self.most(entry[location]), step.distance > 0, staying == .different || staying == .below else {
                        return nil
                    }
                    isAssumed = staying == .different
                    limit = most
                    staying = .below
                }
            }
            let start = entry[exit.counter.from]
            return Self.turns(
                from: start.constant.map { $0 &+ exit.counter.distance },
                isPositive: (isAssumed || start.limit != nil) && exit.counter.distance >= 0,
                by: step.distance,
                to: limit,
                staying: staying
            )
        }.min()
    }

    private static func countdown(_ start: `Object Code`.Value, by step: Int64, at distance: Int64) -> Int64? {
        if step > 0 {
            guard let floor = start.floor, (0...`Object Code`.Bound.largest).contains(floor.most) else { return nil }
            return max(floor.most / step, 1)
        }
        guard let bound = start.highest.map({ $0 &+ 1 }), bound <= `Object Code`.Bound.largest, step >= -`Object Code`.Bound.largest else { return nil }
        if let constant = start.constant, !(constant &+ distance).isMultiple(of: step) { return nil }
        return max(bound &- 1 &+ distance, 0) / -step &+ 1
    }

    private func ending(of step: Step, from entry: `Object Code`.State) -> `Object Code`.Room? {
        exits.lazy.compactMap { exit -> `Object Code`.Room? in
            guard exit.limit == .zero, steps[exit.counter.from]?.distance == step.distance, step.distance > 0,
                let floor = entry[exit.counter.from].floor, floor.most >= step.distance
            else { return nil }
            return `Object Code`.Room(symbol: floor.symbol, most: floor.most - step.distance)
        }.first
    }

    private static func most(_ limit: `Object Code`.Value) -> Int64? {
        limit.room?.most ?? limit.bound.map { $0 - 1 }
    }

    static func turns(from start: Int64?, isPositive: Bool, by step: Int64, to limit: Int64, staying: `Object Code`.Condition) -> Int64? {
        let most = `Object Code`.Bound.most
        guard step.magnitude <= most.magnitude, (0...most).contains(limit), start.map({ (0...most).contains($0) }) ?? isPositive else { return nil }
        switch staying {
        case .different:
            guard let start, (limit - start).isMultiple(of: step), (limit - start) / step >= 0 else { return nil }
            return (limit - start) / step + 1

        case .below, .atMost:
            guard step > 0 else { return nil }
            let end = staying == .atMost ? limit + 1 : limit
            return max(end - (start ?? 0) + step - 1, 0) / step + 1

        case .above, .atLeast:
            guard step < 0, let start else { return nil }
            let end = staying == .atLeast ? limit : limit + 1
            let passed = max(start - end - step, 0) / -step
            return start + passed * step >= 0 ? passed + 1 : nil

        case .equal: return nil
        }
    }

    private static func isStart(_ start: `Object Code`.Value, below most: Int64, staying: `Object Code`.Condition) -> Bool {
        guard most >= 0 else { return false }
        if let constant = start.constant { return (0...most).contains(constant) }
        return staying == .different && start.places.isEmpty
    }

    func bounded(_ state: `Object Code`.State, from entry: `Object Code`.State) -> `Object Code`.State {
        guard let turns = turns(from: entry) else { return state }
        var state = state
        for (location, step) in steps where step.from == location && step.distance != 0 {
            let span = step.distance &* (turns &- 1)
            guard step.distance.magnitude <= UInt64(`Object Code`.Bound.most), span.magnitude < `Object Code`.Bound.most.magnitude else { continue }
            let start = entry[location]
            var value = `Object Code`.Value(isSecret: state[location].isSecret || start.isSecret, isLost: start.isLost)
            if !start.places.isEmpty, !step.isNarrow {
                let ending = ending(of: step, from: entry)
                for place in start.places {
                    if let ending, place.symbol == ending.symbol {
                        value.insert(place.ending(at: ending.most))
                    } else {
                        value.insert(place.moved(by: min(span, 0)).moved(within: Int64(span.magnitude) &+ 1))
                    }
                }
            } else if start.places.isEmpty, let bound = start.bound, span >= 0 || (start.constant ?? 0) &+ span >= 0 {
                let end = bound &+ max(span, 0)
                guard end <= `Object Code`.Bound.largest else { continue }
                value.limit = end
                if span > 0, let constant = start.constant, constant > 0 { value.least = constant }
            } else {
                continue
            }
            state[location] = value
        }
        for exit in exits {
            guard let (most, room) = Self.limit(of: exit, in: state, from: entry), exit.staying == .different || exit.staying == .below,
                let step = steps[exit.counter.from], step.from == exit.counter.from, step.distance > 0, exit.counter.distance == step.distance,
                Self.isStart(entry[exit.counter.from], below: most - step.distance, staying: exit.staying)
            else { continue }
            let short = exit.staying == .different ? step.distance : 1
            var value = `Object Code`.Value(isSecret: state[exit.counter.from].isSecret, limit: most - short + 1)
            value.room = room.map { `Object Code`.Room(symbol: $0.symbol, most: $0.most - short) }
            state[exit.counter.from] = value
        }
        return state
    }

    private static func limit(
        of exit: Exit,
        in state: `Object Code`.State,
        from entry: `Object Code`.State
    ) -> (most: Int64, room: `Object Code`.Room?)? {
        switch exit.limit {
        case .held(let limit):
            guard entry[limit].constant == nil, let most = most(entry[limit]), Self.most(state[limit]) == most,
                state[limit].room == entry[limit].room
            else { return nil }
            return (most, entry[limit].room)

        case .constant(let constant):
            guard entry[exit.counter.from].constant == nil, exit.staying == .different, (0...`Object Code`.Bound.largest).contains(constant) else {
                return nil
            }
            return (constant, nil)

        case .zero: return nil
        }
    }
}
