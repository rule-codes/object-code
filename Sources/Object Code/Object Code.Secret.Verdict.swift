import Product_Macro

extension `Object Code`.Secret {
    @Memberwise
    @frozen public struct Verdict: Hashable {
        public let function: String
        public let object: String
        public let marks: [`Object Code`.Line?]
        public let findings: [Finding]
        public let escapes: Bool
    }
}

extension `Object Code`.Secret.Verdict {
    public var leaks: [`Object Code`.Secret.Finding] {
        findings.filter({ $0.kind.isLeak })
    }

    public var unknowns: [`Object Code`.Secret.Finding] {
        findings.filter({ $0.kind.isUnknown })
    }

    var judgedElsewhere: Self {
        Self(function: function, object: object, marks: marks, findings: findings.filter { $0.kind == .release }, escapes: escapes)
    }

    public var isClean: Bool { !findings.contains { $0.kind.isLeak || $0.kind.isUnknown } }
}
