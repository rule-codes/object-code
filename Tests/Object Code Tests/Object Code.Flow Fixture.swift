import Object_Code

enum `Object Code.Flow Fixture` {
    static let command =
        "clang -target <target> -gdwarf-4 -c fixture.s && llvm-objcopy --remove-section=.debug_info --remove-section=.debug_aranges --remove-section=.debug_abbrev fixture.o"
}

extension `Object Code.Flow Fixture` {
    static func summary(_ verdict: `Object Code`.Secret.Verdict) -> String {
        let findings = verdict.findings.map { finding in
            let name = finding.function == verdict.function ? "" : finding.function + "."
            return " \(name)\(Self.name(of: finding.kind)) \(finding.line?.line ?? 0)"
        }
        return "\(verdict.function):\(findings.joined(separator: ","))\(verdict.escapes ? " ^" : "")"
    }

    static func name(of kind: `Object Code`.Secret.Finding.Kind) -> String {
        switch kind {
        case .unknown(.call(let name)): "call(\(name))"
        case .unknown(let unknown): "\(unknown)?"
        default: "\(kind)"
        }
    }

    static func summaries(of object: [UInt8]) throws -> [String: String] {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "fixture.o", bytes: object)])
        return Dictionary(verdicts.map { ($0.function, summary($0)) }, uniquingKeysWith: { $1 })
    }

    static func lines(_ text: String) -> [String] { text.split(separator: "\n").map(String.init) }
}
