extension `Object Code`.Program.Body {
    internal struct Followed: Equatable {
        var registers: [`Object Code`.Location: Loop.Step]
        var slots: [`Object Code`.Address: Loop.Step] = [:]
    }
}

extension `Object Code`.Program.Body.Followed {
    func agreeing(with other: Self) -> Self {
        Self(
            registers: registers.filter { other.registers[$0.key] == $0.value },
            slots: slots.filter { other.slots[$0.key] == $0.value }
        )
    }
}
