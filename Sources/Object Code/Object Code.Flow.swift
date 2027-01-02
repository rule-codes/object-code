extension `Object Code` {
    internal final class Flow {
        let program: Program
        let limit: Int
        var summaries: [Key: Summary] = [:]
        var active: [Key: (depth: Int, summary: Summary)] = [:]
        var steps = 0
        var demands: [Program.Entry: Demand] = [:]
        var widened: [Widening: State] = [:]
        var contexts: [Widening: Set<State>] = [:]
        let bound: Int
        var held = 0
        var isFull = false
        var holders: [Program.Entry: (name: String, values: Int)] = [:]

        init(_ program: Program, limit: Int, bound: Int) {
            self.program = program
            self.limit = limit
            self.bound = bound
        }
    }
}

extension `Object Code`.Flow {
    static let depth = 48
    static let width = 24
    static let nested = 4
}

extension `Object Code`.Flow {
    func hold(_ values: Int, of entry: `Object Code`.Program.Entry, named name: String) {
        held += values
        if held > bound { isFull = true }
        holders[entry, default: (name, 0)].values += values
    }

    func drop(_ values: Int, of entry: `Object Code`.Program.Entry) {
        held -= values
        holders[entry]?.values -= values
    }

    func key(_ entry: `Object Code`.Program.Entry, _ given: `Object Code`.State) -> Key {
        var state = given.unnamed()
        let holdsSecret = state.holdsSecret
        let widening = Widening(entry: entry, holdsSecret: holdsSecret)
        let outer = active.filter { $0.key.entry == entry && $0.key.state.holdsSecret == holdsSecret }
        if let last = outer.max(by: { $0.value.depth < $1.value.depth }) {
            var joined = last.key.state
            _ = joined.join(state)
            state = outer.count >= Self.nested ? joined.widened : joined
        }
        if let held = widened[widening] {
            var joined = held
            _ = joined.join(state)
            widened[widening] = joined
            return Key(entry: entry, state: joined)
        }
        contexts[widening, default: []].insert(state)
        if let seen = contexts[widening], seen.count >= Self.width { widened[widening] = state }
        return Key(entry: entry, state: state)
    }

    func verdict(of root: `Object Code`.Program.Entry, _ body: `Object Code`.Program.Body) -> (verdict: `Object Code`.Secret.Verdict, isOpen: Bool) {
        let image = program.image(of: root)
        let function = body.function
        let isARM = image.isARM
        var state = `Object Code`.State()
        for location in (0..<32).map(`Object Code`.Location.general) where location != `Object Code`.Call.Convention.stack(isARM: isARM) {
            state[location] = `Object Code`.Value(`Object Code`.Place(region: .entry(location), offset: 0, isExact: true))
        }
        var summary = summary(of: Key(entry: root, state: state), body, depth: 0)
        if isFull, let most = holders.max(by: { ($0.value.values, $1.key.address) < ($1.value.values, $0.key.address) }) {
            summary.findings.insert(Site(kind: .unknown(.size), function: most.key, name: most.value.name, address: most.key.address))
        }
        let marks = image.marks.filter { program.holds($0.key, in: root) }
            .sorted { $0.key < $1.key }
            .flatMap { address, marks in
                marks.filter { !$0.isRelease }.map { _ in image.unit.lines.line(at: address, from: function.start) }
            }
        let escapes = [summary.exit, summary.thrown].compactMap({ $0 }).contains { exit in
            body.results(isARM: isARM).contains { exit[$0].isSecret || exit.reach(exit[$0]).isSecret }
                || exit.memory.values.contains(where: { $0.isSecret })
        }
        let verdict = `Object Code`.Secret.Verdict(
            function: function.name,
            object: image.unit.object,
            marks: marks,
            findings: summary.findings.map(finding).sorted {
                ($0.function, $0.address, "\($0.kind)") < ($1.function, $1.address, "\($1.kind)")
            },
            escapes: escapes
        )
        return (verdict, !summary.given.isEmpty && !verdict.isClean)
    }

    private func finding(_ site: Site) -> `Object Code`.Secret.Finding {
        `Object Code`.Secret.Finding(
            kind: site.kind,
            function: site.name,
            address: site.address,
            line: program.image(of: site.function).unit.lines.line(at: site.address, from: site.function.address)
        )
    }

    func summary(of key: Key, _ body: `Object Code`.Program.Body, depth: Int) -> Summary {
        if let summary = summaries[key] { return summary }
        if let held = active[key] {
            var summary = held.summary
            summary.lowest = min(summary.lowest, held.depth)
            return summary
        }
        guard depth < Self.depth, steps < limit, !isFull else { return Summary(isCut: true) }
        var summary = Summary()
        while true {
            active[key] = (depth, summary)
            var pass = Pass(flow: self, key: key, body: body, depth: depth)
            var next = pass.run()
            let isRecursive = next.lowest <= depth
            next.lowest = next.lowest >= depth ? .max : next.lowest
            if isRecursive {
                next.exit = next.exit?.settled(after: summary.exit) ?? summary.exit
                next.thrown = next.thrown?.settled(after: summary.thrown) ?? summary.thrown
            }
            let isStable = next.exit == summary.exit && next.thrown == summary.thrown && next.findings == summary.findings
            summary = next
            if !isRecursive || isStable || isFull { break }
        }
        active[key] = nil
        if summary.lowest == .max {
            summaries[key] = summary
            hold(key.state.size &+ (summary.exit?.size ?? 0) &+ (summary.thrown?.size ?? 0), of: key.entry, named: body.function.name)
        }
        return summary
    }
}
