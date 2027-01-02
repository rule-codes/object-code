import Standard_Library_Extensions

extension `Object Code`.Program {
    internal struct Body {
        let function: Function
        let resumed: [Function]
        let isAsync: Bool
        let instructions: [`Object Code`.Instruction]
        let tails: [UInt64: ArraySlice<`Object Code`.Instruction>]
        let leaders: Set<UInt64>
        let isComplete: Bool
        let isThrowing: Bool
        let limits: [Int64]
    }
}

extension `Object Code`.Program.Body {
    typealias Function = (name: String, isExternal: Bool, start: UInt64, end: UInt64)

    init(_ function: Function, resumed: [Function] = [], in image: `Object Code`.Image) {
        var instructions: [`Object Code`.Instruction] = []
        var leaders: Set<UInt64> = []
        var tails: [UInt64: ArraySlice<`Object Code`.Instruction>] = [:]
        var isComplete = true
        for part in [function] + resumed {
            leaders.insert(part.start)
            let read = Self.instructions(of: part, in: image)
            isComplete = isComplete && (read.last?.next ?? part.start) >= part.end
            for instruction in read {
                switch instruction.control {
                case .jump(let target), .branch(let target, _, _):
                    if case .address(let address) = target { leaders.insert(address) }
                    leaders.insert(instruction.next)

                case .jumpValue, .end, .trap: leaders.insert(instruction.next)
                case .next, .call, .callValue: break
                }
            }
            var tail = read[...]
            while let first = tail.first {
                tails[first.address] = tail
                tail = tail.dropFirst()
            }
            instructions += read
        }
        self.init(
            function: function,
            resumed: resumed,
            isAsync: !resumed.isEmpty || (Self.isNamedAsync(function.name) && !instructions.contains { $0.control == .end }),
            instructions: instructions,
            tails: tails,
            leaders: leaders,
            isComplete: isComplete,
            isThrowing: !instructions.contains { Self.isRestoring($0, `Object Code`.Call.Convention.error(isARM: image.isARM), isARM: image.isARM) },
            limits: Set(
                instructions.lazy.flatMap({ $0.effects }).compactMap { effect in
                    switch effect {
                    case .compare(_, let limit): limit
                    case .bound(_, let limit) where limit <= `Object Code`.Bound.largest: limit
                    case .constant(_, let value) where (16...`Object Code`.Bound.largest).contains(value) && value & (value - 1) == 0: value + 1
                    default: nil
                    }
                }
            ).sorted()
        )
    }

    private static func isRestoring(_ instruction: `Object Code`.Instruction, _ location: `Object Code`.Location, isARM: Bool) -> Bool {
        let stack = `Object Code`.Call.Convention.stack(isARM: isARM)
        let isPopped = instruction.effects.contains(.offset(stack, stack, 8))
        return instruction.effects.contains { effect in
            switch effect {
            case .move(let into, let from): !isARM && isPopped && into == location && from == .scratch
            case .load(let into, let address, _): isARM && into.contains(location) && address.base == .scratch
            default: false
            }
        }
    }

    private static func isNamedAsync(_ name: String) -> Bool {
        (name.hasPrefix("$s") || name.hasPrefix("_$s")) && name.range(of: "Ya") != nil
    }

    private static func instructions(of function: Function, in image: `Object Code`.Image) -> [`Object Code`.Instruction] {
        var instructions: [`Object Code`.Instruction] = []
        var at = function.start
        let section = image.section(at: function.start)
        let code = section?.bytes ?? []
        var rest = code.dropFirst(max(0, Int(truncatingIfNeeded: at &- (section?.start ?? at))))
        while at < function.end, let instruction = instruction(taking: &rest, of: code, at: at, in: image) {
            instructions.append(instruction)
            at = instruction.next
        }
        return instructions
    }

    private static func instruction(
        taking rest: inout ArraySlice<UInt8>,
        of code: [UInt8],
        at address: UInt64,
        in image: `Object Code`.Image
    ) -> `Object Code`.Instruction? {
        guard image.isARM else {
            return `Object Code`.Decoder.AMD64.instruction(taking: &rest, of: code, at: address) { image.relocations[$0] }
        }
        let bytes = rest.prefix(4)
        guard bytes.count == 4 else { return nil }
        rest = rest.dropFirst(4)
        let word = bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return `Object Code`.Decoder.ARM.instruction(word, at: address, relocation: image.relocations[address])
    }

    func isRead(slot displacement: Int64, from stack: `Object Code`.Location, beyond register: `Object Code`.Location) -> Bool {
        instructions.contains { instruction in
            instruction.effects.contains { effect in
                guard case .load(let into, let address, _) = effect else { return false }
                return address.base == stack && address.index == nil && address.displacement == displacement && into != [register]
            }
        }
    }

    func inside(_ target: `Object Code`.Target) -> UInt64? {
        if case .address(let address) = target, tails[address] != nil { address } else { nil }
    }

    var targets: [UInt64] {
        instructions.flatMap { instruction in
            let aimed = instruction.effects.compactMap { if case .address(_, let address) = $0 { address.target } else { nil } }
            let jumped: [`Object Code`.Target] =
                switch instruction.control {
                case .jump(let target), .branch(let target, _, _): [target]
                default: []
                }
            return (aimed + jumped).compactMap { if case .address(let address) = $0 { address } else { nil } }
        }
    }

    private var parts: [Function] { [function] + resumed }

    var starts: [UInt64] { parts.map({ $0.start }) }

    private func part(holding address: UInt64) -> Function? { parts.first { $0.start <= address && address < $0.end } }

    func passed(isARM: Bool) -> [`Object Code`.Location] {
        `Object Code`.Call.Convention.passed(isARM: isARM) + (isAsync ? [`Object Code`.Call.Convention.context(isARM: isARM)] : [])
    }

    func results(isARM: Bool) -> [`Object Code`.Location] {
        isAsync ? `Object Code`.Call.Convention.passed(isARM: isARM) : `Object Code`.Call.Convention.results(isARM: isARM)
    }

    var handedThrough: Set<`Object Code`.Location> {
        let results = (0..<8).map(`Object Code`.Location.general)
        var written: Set<`Object Code`.Location> = []
        for instruction in instructions where instruction.control != .end {
            guard instruction.control == .next, !instruction.effects.contains(where: { $0.isMemory }) else { return [] }
            written.formUnion(instruction.effects.flatMap { $0.writes })
        }
        guard let last = results.last(where: written.contains) else { return [] }
        return Set(results.prefix { $0 != last }).subtracting(written)
    }

    func landings(from address: UInt64, isARM: Bool) -> [UInt64] {
        let stack = `Object Code`.Call.Convention.stack(isARM: isARM)
        let part = part(holding: address) ?? function
        let isPrologue = tails[part.start]?.first?.effects.contains { $0.writes.contains(stack) } ?? false
        return leaders.filter { part.start <= $0 && $0 < part.end && tails[$0] != nil && !(isPrologue && $0 == part.start) }.sorted()
    }

    func isGuard(_ address: UInt64?) -> Bool {
        let end = address.flatMap { tails[$0] }?.first { $0.control != .next }
        return if case .call(.symbol(let name, _))? = end?.control { name.hasSuffix("__stack_chk_fail") } else { false }
    }

    func endsInTrap(from address: UInt64) -> Bool {
        guard let tail = tails[address] else { return false }
        let end = tail.first { instruction in
            switch instruction.control {
            case .next, .call: false
            default: true
            }
        }
        return (end?.control ?? .trap) == .trap
    }
}

extension `Object Code`.Program.Body {
    func reading(isARM: Bool, at sites: Set<UInt64>, isTable: (`Object Code`.Target) -> Bool) -> Reading {
        var reading = Reading()
        guard isComplete else { return reading }
        var entries: [UInt64: `Object Code`.Program.Body.Holding] = [function.start: .init(isARM: isARM)]
        var jumps: [UInt64: Bool] = [:]
        var dispatched: `Object Code`.Program.Body.Holding?
        var isStable = false
        while !isStable {
            isStable = true
            var held: `Object Code`.Program.Body.Holding?
            func flow(_ state: `Object Code`.Program.Body.Holding, to address: UInt64) {
                let joined = entries[address].map { $0.joined(state) } ?? state
                guard entries[address] != joined else { return }
                entries[address] = joined
                isStable = false
            }
            for instruction in instructions {
                if leaders.contains(instruction.address) {
                    if let held { flow(held, to: instruction.address) }
                    held = entries[instruction.address]
                }
                guard var state = held else { continue }
                for effect in instruction.effects { state.apply(effect) }
                held = state
                if sites.contains(instruction.address) { reading.held[instruction.address] = state }
                switch instruction.control {
                case .next: break

                case .call:
                    for location in `Object Code`.Call.Convention.clobbered(isARM: isARM) { state.registers[location] = nil }
                    held = state

                case .callValue(let location):
                    reading.callees[instruction.address] = state.registers[location]
                    for location in `Object Code`.Call.Convention.clobbered(isARM: isARM) { state.registers[location] = nil }
                    held = state

                case .jump(let target):
                    if let address = inside(target) { flow(state, to: address) }
                    held = nil

                case .branch(let target, _, _):
                    if let address = inside(target) { flow(state, to: address) }

                case .jumpValue(let location):
                    reading.callees[instruction.address] = state.registers[location]
                    let isReturn = state.registers[location] == .resume
                    var isSwitch = false
                    if case .landing(let table)? = state.registers[location] { isSwitch = isTable(table) }
                    jumps[instruction.address] = isReturn || isSwitch
                    if !isReturn {
                        let joined = dispatched.map { $0.joined(state) } ?? state
                        if dispatched != joined {
                            dispatched = joined
                            isStable = false
                        }
                    }
                    held = nil

                case .end, .trap: held = nil
                }
            }
            if isStable, let dispatched, !leaders.allSatisfy({ tails[$0] == nil || entries[$0] != nil }) {
                for leader in leaders where tails[leader] != nil { flow(dispatched, to: leader) }
            }
        }
        reading.local = Set(jumps.filter({ $0.value }).keys)
        return reading
    }
}
