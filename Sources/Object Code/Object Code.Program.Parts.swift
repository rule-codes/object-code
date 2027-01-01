extension `Object Code`.Program {
    internal struct Parts {
        private(set) var resumed: [UInt64: [`Object Code`.Program.Body.Function]] = [:]
        private(set) var owners: [UInt64: UInt64] = [:]
    }
}

extension `Object Code`.Program.Parts {
    init(_ functions: [`Object Code`.Program.Body.Function]) {
        let parts = functions.compactMap { part in Self.owner(of: part.name).map { (part: part, owner: $0) } }
        guard !parts.isEmpty else { return }
        let named = Dictionary(functions.map { ($0.name, $0.start) }, uniquingKeysWith: { first, _ in first })
        for (part, name) in parts {
            guard let owner = named[name] else { continue }
            resumed[owner, default: []].append(part)
            owners[part.start] = owner
        }
    }

    static func owner(of name: String) -> String? {
        guard name.hasSuffix("_") else { return nil }
        var rest = name.dropLast()
        while let last = rest.last, ("0"..."9").contains(last) { rest = rest.dropLast() }
        return rest.hasSuffix("TQ") || rest.hasSuffix("TY") ? String(rest.dropLast(2)) : nil
    }
}
