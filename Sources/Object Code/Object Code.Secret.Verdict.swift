import Product_Macro

extension `Object Code`.Secret {
    @Memberwise
    @frozen public struct Verdict: Sendable, Hashable {
        public let function: String
        public let object: String
        public let marks: [`Object Code`.Line?]
        public let findings: [Finding]
        public let escapes: Bool
    }
}

extension `Object Code`.Secret.Verdict {
    public var leaks: [`Object Code`.Secret.Finding] {
        findings.filter(\.kind.isLeak)
    }

    public var unknowns: [`Object Code`.Secret.Finding] {
        findings.filter(\.kind.isUnknown)
    }

    public var isClean: Bool { !findings.contains { $0.kind.isLeak || $0.kind.isUnknown } }
}
