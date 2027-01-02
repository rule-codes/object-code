extension `Object Code` {
    public enum Secret {}
}

extension `Object Code`.Secret {
    public static func verdicts(reading objects: [(label: String, bytes: [UInt8])]) throws(`Object Code`.Error) -> [Verdict] {
        try verdicts(reading: objects, steps: 20_000_000, bound: 4_000_000)
    }

    package static func verdicts(
        reading objects: [(label: String, bytes: [UInt8])],
        steps: Int = 20_000_000,
        bound: Int = 4_000_000
    ) throws(`Object Code`.Error) -> [Verdict] {
        var images: [`Object Code`.Image] = []
        images.reserveCapacity(objects.count)
        for object in objects {
            images.append(try `Object Code`.Image(object: object.label, bytes: object.bytes))
        }
        let program = `Object Code`.Program(images)
        var verdicts: [`Object Code`.Program.Entry: Verdict] = [:]
        var open: Set<`Object Code`.Program.Entry> = []
        var pending = program.roots
        while !pending.isEmpty {
            var followed: Set<`Object Code`.Program.Entry> = []
            for (entry, body) in pending {
                let (verdict, isOpen) = `Object Code`.Flow(program, limit: steps, bound: bound).verdict(of: entry, body)
                verdicts[entry] = verdict
                if isOpen { open.insert(entry) }
                if isOpen || verdict.escapes { followed.insert(entry) }
            }
            pending = program.callers(of: followed).filter { verdicts[$0.entry] == nil }
        }
        for entry in program.judged(by: Set(verdicts.keys), of: open) { verdicts[entry] = verdicts[entry]?.judgedElsewhere }
        return verdicts.sorted { ($0.key.image, $0.key.address) < ($1.key.image, $1.key.address) }.map({ $0.value })
    }
}
