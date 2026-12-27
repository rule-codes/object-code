extension `Object Code` {
    internal struct Instruction: Hashable {
        let address: UInt64
        let next: UInt64
        var effects: [Effect]
        var control: Control
    }
}
