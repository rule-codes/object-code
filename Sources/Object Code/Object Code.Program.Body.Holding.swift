extension `Object Code`.Program.Body {
    internal struct Holding: Hashable {
        var registers: [`Object Code`.Location: Held]
        var slots: [Int64: Held] = [:]
    }
}

extension `Object Code`.Program.Body.Holding {
    init(isARM: Bool) {
        var registers: [`Object Code`.Location: `Object Code`.Program.Body.Held] = [:]
        for location in `Object Code`.Call.Convention.arguments(isARM: isARM) { registers[location] = .given(location) }
        registers[`Object Code`.Call.Convention.context(isARM: isARM)] = .context(0)
        registers[`Object Code`.Call.Convention.stack(isARM: isARM)] = .stack(0)
        self.init(registers: registers)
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
        case .address(let into, let address): registers[into] = named(by: address) ?? place(of: address)
        case .narrow(let into, let from): registers[into] = registers[from].flatMap { if case .entry = $0 { $0 } else { nil } }
        case .sum(let into, let left, let right): registers[into] = Self.landing(registers[left], registers[right])

        case .select(let into, let from, let other, _):
            registers[into] = registers[other] == registers[from] ? registers[from] : nil

        case .choose(let into, let from, _):
            let held = from.map { registers[$0] }
            registers[into] = held.dropFirst().allSatisfy { $0 == held.first } ? held.first.flatMap({ $0 }) : nil

        case .load(let into, let address, let width):
            let isIndexed = address.index != nil || address.target != nil
            let held = into.count != 1 ? nil : isIndexed ? indexed(by: address, width: width) : width == 8 ? loaded(from: address) : nil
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

    private func named(by address: `Object Code`.Address) -> `Object Code`.Program.Body.Held? {
        guard address.base == nil, address.index == nil, let target = address.target else { return nil }
        return .code(target)
    }

    private func indexed(by address: `Object Code`.Address, width: Int) -> `Object Code`.Program.Body.Held? {
        guard address.index != nil else { return nil }
        let table: `Object Code`.Target
        if let target = address.target {
            guard address.base == nil else { return nil }
            table = target
        } else if let base = address.base, case .code(let target)? = registers[base], address.displacement == 0 {
            table = target
        } else {
            return nil
        }
        return switch width {
        case 4: .entry(table)
        case 8: .landing(table)
        default: nil
        }
    }

    private static func landing(
        _ left: `Object Code`.Program.Body.Held?,
        _ right: `Object Code`.Program.Body.Held?
    ) -> `Object Code`.Program.Body.Held? {
        switch (left, right) {
        case (.entry(let entry)?, .code(let table)?), (.code(let table)?, .entry(let entry)?): entry == table ? .landing(table) : nil
        default: nil
        }
    }

    private func loaded(from address: `Object Code`.Address) -> `Object Code`.Program.Body.Held? {
        switch place(of: address) {
        case .context(0): .parent(0)
        case .context(8), .parent(8): .resume
        case .stack(let offset): slots[offset]
        case .context, .parent, .resume, .given, .code, .entry, .landing, nil: nil
        }
    }
}
