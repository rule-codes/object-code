extension `Object Code`.Secret {
    internal struct Mark: Hashable {
        let isRelease: Bool
        let isWord: Bool
        let register: Int
    }
}

extension `Object Code`.Secret.Mark {
    static func read(_ bytes: [UInt8]) -> [(field: Int, mark: Self)] {
        var marks: [(field: Int, mark: Self)] = []
        var rest = bytes[...]
        while rest.count > 8 {
            let text = rest.dropFirst(8).prefix { $0 != 0 }
            if let mark = Self(String(decoding: text, as: UTF8.self)) { marks.append((rest.startIndex, mark)) }
            rest = rest.dropFirst(8).dropFirst(text.count).dropFirst()
        }
        return marks
    }

    init?(_ text: String) {
        let parts = text.split(separator: " ")
        guard parts.count == 2, let register = Self.register(parts[1]) else { return nil }
        switch parts[0] {
        case "mark-word": self.init(isRelease: false, isWord: true, register: register)
        case "mark-bytes": self.init(isRelease: false, isWord: false, register: register)
        case "release-word": self.init(isRelease: true, isWord: true, register: register)
        case "release-bytes": self.init(isRelease: true, isWord: false, register: register)
        default: return nil
        }
    }

    private static func register(_ name: Substring) -> Int? {
        if name.hasPrefix("%") { return names.firstIndex(of: String(name.dropFirst())) }
        guard name.hasPrefix("x"), let register = Int(name.dropFirst()), (0...30).contains(register) else { return nil }
        return register
    }

    private static let names = [
        "rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
    ]
}
