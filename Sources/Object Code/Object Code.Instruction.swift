extension `Object Code` {
    internal struct Instruction: Hashable {
        let address: UInt64
        let length: Int
        var effects: [Effect] = []
        var control: Control = .next
    }
}

extension `Object Code`.Instruction {
    var next: UInt64 { address &+ UInt64(length) }
}
