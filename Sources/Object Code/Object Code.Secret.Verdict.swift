extension `Object Code`.Secret {
    @frozen public struct Verdict: Sendable, Hashable {
        public let function: String
        public let object: String
        public let marks: [`Object Code`.Line?]
        public let findings: [Finding]
        public let escapes: Bool

        public init(
            function: String,
            object: String,
            marks: [`Object Code`.Line?],
            findings: [Finding],
            escapes: Bool
        ) {
            self.function = function
            self.object = object
            self.marks = marks
            self.findings = findings
            self.escapes = escapes
        }
    }
}

extension `Object Code`.Secret.Verdict {
    public var leaks: [`Object Code`.Secret.Finding] {
        findings.filter { [.branch, .address, .time].contains($0.kind) }
    }

    public var unknowns: [`Object Code`.Secret.Finding] {
        findings.filter { if case .unknown = $0.kind { true } else { false } }
    }

    public var isClean: Bool { leaks.isEmpty && unknowns.isEmpty }
}
