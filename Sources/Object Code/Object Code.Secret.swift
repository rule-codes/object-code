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
        return program.roots.map { `Object Code`.Flow(program, limit: steps, bound: bound).verdict(of: $0.entry, $0.body) }
    }
}
