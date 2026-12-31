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
            switch exit.limit {
            case .constant(let constant): limit = constant

            case .held(let location):
                if let constant = entry[location].constant {
                    limit = constant
                } else {
                    guard let most = Self.most(entry[location]), step.distance > 0, staying == .different || staying == .below else {
                        return nil
                    }
                    limit = most
                    staying = .below
                }
            }
            let start = entry[exit.counter.from]
            return Self.turns(
                from: start.constant.map { $0 &+ exit.counter.distance },
                isPositive: start.limit != nil && exit.counter.distance >= 0,
                by: step.distance,
                to: limit,
                staying: staying
            )
        }.min()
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

    func bounded(_ state: `Object Code`.State, from entry: `Object Code`.State) -> `Object Code`.State {
        guard let turns = turns(from: entry) else { return state }
        var state = state
        for (location, step) in steps where step.from == location && step.distance != 0 {
            let span = step.distance &* (turns &- 1)
            guard step.distance.magnitude <= UInt64(`Object Code`.Bound.most), span.magnitude < `Object Code`.Bound.most.magnitude else { continue }
            let start = entry[location]
            var value = `Object Code`.Value(isSecret: state[location].isSecret || start.isSecret, isLost: start.isLost)
            if !start.places.isEmpty, !step.isNarrow {
                for place in start.places { value.insert(place.moved(by: min(span, 0)).moved(within: Int64(span.magnitude) &+ 1)) }
            } else if start.places.isEmpty, let bound = start.bound, span >= 0 || (start.constant ?? 0) &+ span >= 0 {
                let end = bound &+ max(span, 0)
                guard end <= `Object Code`.Bound.largest else { continue }
                value.limit = end
            } else {
                continue
            }
            state[location] = value
        }
        for exit in exits {
            guard case .held(let limit) = exit.limit, entry[limit].constant == nil, let most = Self.most(entry[limit]),
                Self.most(state[limit]) == most, state[limit].room == entry[limit].room,
                exit.staying == .different || exit.staying == .below,
                let step = steps[exit.counter.from], step.from == exit.counter.from, step.distance > 0, exit.counter.distance == step.distance,
                let start = entry[exit.counter.from].constant, start >= 0, start <= most - step.distance
            else { continue }
            var value = `Object Code`.Value(isSecret: state[exit.counter.from].isSecret, limit: most - step.distance + 1)
            value.room = entry[limit].room.map { `Object Code`.Room(symbol: $0.symbol, most: $0.most - step.distance) }
            state[exit.counter.from] = value
        }
        return state
    }
}
