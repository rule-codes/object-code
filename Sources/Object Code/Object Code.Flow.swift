extension `Object Code` {
    internal final class Flow {
        let program: Program
        var summaries: [Key: Summary] = [:]
        var active: [Key: (depth: Int, summary: Summary)] = [:]
        var steps = 0
        var demands: [Program.Entry: Demand] = [:]
        var widened: [Widening: State] = [:]
        var contexts: [Widening: Set<State>] = [:]

        init(_ program: Program) {
            self.program = program
        }
    }
}

extension `Object Code`.Flow {
    static let limit = 20_000_000
    static let depth = 48
    static let width = 24
}

extension `Object Code`.Flow {
    func key(_ entry: `Object Code`.Program.Entry, _ state: `Object Code`.State) -> Key {
        let holdsSecret = state.registers.contains(where: \.isSecret) || state.memory.values.contains(where: \.isSecret)
        let widening = Widening(entry: entry, holdsSecret: holdsSecret)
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

    func verdict(of root: `Object Code`.Program.Entry) -> `Object Code`.Secret.Verdict? {
        let image = program.images[root.image]
        guard let index = program.function(at: root) else { return nil }
        let function = image.unit.functions[index]
        let isARM = image.isARM
        var state = `Object Code`.State()
        for register in 0..<32 where register != `Object Code`.Call.Convention.stack(isARM: isARM).index {
            state.registers[register] = `Object Code`.Value(`Object Code`.Place(region: .entry(register), offset: 0, isExact: true))
        }
        let summary = summary(of: Key(entry: root, state: state), depth: 0)
        let marks = image.marks.filter { function.start <= $0.key && $0.key < function.end }
            .sorted { $0.key < $1.key }
            .flatMap { address, marks in
                marks.filter { !$0.isRelease }.map { _ in image.unit.lines.line(at: address, from: function.start) }
            }
        let escapes = summary.exit.map { exit in
            `Object Code`.Call.Convention.results(isARM: isARM).contains { exit[$0].isSecret || exit.reach(exit[$0]).isSecret }
                || exit.memory.contains { region, content in
                    if region == .frame { false } else if region.isAllocation { false } else { content.isSecret }
                }
        }
        return `Object Code`.Secret.Verdict(
            function: function.name,
            object: image.unit.object,
            marks: marks,
            findings: summary.findings.map(finding).sorted {
                ($0.function, $0.address, "\($0.kind)") < ($1.function, $1.address, "\($1.kind)")
            },
            escapes: escapes ?? false
        )
    }

    private func finding(_ site: Site) -> `Object Code`.Secret.Finding {
        let unit = program.images[site.function.image].unit
        let name = program.function(at: site.function).map { unit.functions[$0].name } ?? ""
        return `Object Code`.Secret.Finding(
            kind: site.kind,
            function: name,
            address: site.address,
            line: unit.lines.line(at: site.address, from: site.function.address)
        )
    }

    func summary(of key: Key, depth: Int) -> Summary {
        if let summary = summaries[key] { return summary }
        if let held = active[key] {
            var summary = held.summary
            summary.lowest = min(summary.lowest, held.depth)
            return summary
        }
        guard depth < Self.depth, steps < Self.limit, let body = program.body(key.entry) else {
            return Summary(isCut: true)
        }
        var summary = Summary()
        while true {
            active[key] = (depth, summary)
            var pass = Pass(flow: self, key: key, body: body, depth: depth)
            var next = pass.run()
            let isRecursive = next.lowest <= depth
            next.lowest = next.lowest >= depth ? .max : next.lowest
            if isRecursive { next.exit = next.exit?.settled(after: summary.exit) }
            let isStable = next.exit == summary.exit && next.findings.isSubset(of: summary.findings)
            next.findings.formUnion(summary.findings)
            summary = next
            if !isRecursive || isStable { break }
        }
        active[key] = nil
        if summary.lowest == .max { summaries[key] = summary }
        return summary
    }
}
