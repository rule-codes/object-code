extension `Object Code` {
    @frozen public enum Secret {}
}

extension `Object Code`.Secret {
    public static func verdicts(reading objects: [(label: String, bytes: [UInt8])]) throws(`Object Code`.Error) -> [Verdict] {
        var images: [`Object Code`.Image] = []
        images.reserveCapacity(objects.count)
        for object in objects {
            images.append(try `Object Code`.Image(object: object.label, bytes: object.bytes))
        }
        let program = `Object Code`.Program(images)
        return program.roots.compactMap { `Object Code`.Flow(program).verdict(of: $0) }
    }
}
