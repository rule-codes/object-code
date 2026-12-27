extension `Object Code`.Program.Body {
    internal struct Holding: Hashable {
        var registers: [`Object Code`.Location: Held]
        var slots: [Int64: Held] = [:]
    }
}

extension `Object Code`.Program.Body.Holding {
    init(isARM: Bool) {
        self.init(registers: [
            `Object Code`.Call.Convention.context(isARM: isARM): .context(0),
            `Object Code`.Call.Convention.stack(isARM: isARM): .stack(0),
        ])
    }

    func joined(_ other: Self) -> Self {
        Self(
            registers: registers.filter { other.registers[$0.key] == $0.value },
            slots: slots.filter { other.slots[$0.key] == $0.value }
        )
    }

    mutating func apply(_ effect: `Object Code`.Effect) {
        switch effect {
        case .move(let into, let from): registers[into] = registers[from]
        case .offset(let into, let from, let distance): registers[into] = registers[from]?.moved(by: distance)
        case .address(let into, let address): registers[into] = place(of: address)

        case .choose(let into, let from, _):
            let held = from.map { registers[$0] }
            registers[into] = held.dropFirst().allSatisfy { $0 == held.first } ? held.first.flatMap(\.self) : nil

        case .load(let into, let address, let width):
            let held = into.count == 1 && width == 8 ? loaded(from: address) : nil
            for location in into { registers[location] = held }

        case .store(let from, let address, let width):
            guard case .stack(let start)? = place(of: `Object Code`.Address(base: address.base, displacement: address.displacement)) else { return }
            let end = start &+ Int64(width)
            slots = slots.filter { $0.key &+ 8 <= start || $0.key >= end }
            guard address.index == nil, from.count == 1, width == 8, let location = from.first else { return }
            slots[start] = registers[location]

        default:
            for location in effect.writes { registers[location] = nil }
        }
    }

    private func place(of address: `Object Code`.Address) -> `Object Code`.Program.Body.Held? {
        guard address.index == nil, address.target == nil, let base = address.base else { return nil }
        return registers[base]?.moved(by: address.displacement)
    }

    private func loaded(from address: `Object Code`.Address) -> `Object Code`.Program.Body.Held? {
        switch place(of: address) {
        case .context(0): .parent(0)
        case .context(8), .parent(8): .resume
        case .stack(let offset): slots[offset]
        case .context, .parent, .resume, nil: nil
        }
    }
}
