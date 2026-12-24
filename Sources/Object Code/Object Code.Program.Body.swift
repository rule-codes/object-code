extension `Object Code`.Program {
    internal struct Body {
        let instructions: [`Object Code`.Instruction]
        let positions: [UInt64: Int]
        let leaders: Set<UInt64>
        let isComplete: Bool
        let limits: [Int64]
    }
}

extension `Object Code`.Program.Body {
    init(
        _ function: (name: String, isExternal: Bool, start: UInt64, end: UInt64),
        in image: `Object Code`.Image,
        section: `Object Code`.Image.Section
    ) {
        var instructions: [`Object Code`.Instruction] = []
        var leaders: Set<UInt64> = [function.start]
        var at = function.start
        var isComplete = true
        let end = min(function.end, section.start &+ UInt64(section.bytes.count))
        while at < end {
            let offset = Int(at &- section.start)
            let decoded: `Object Code`.Instruction?
            if image.isARM {
                guard offset + 4 <= section.bytes.count else { break }
                let word = section.bytes[offset..<(offset + 4)].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                decoded = `Object Code`.Decoder.ARM.instruction(word, at: at, relocation: image.relocations[at])
            } else {
                decoded = `Object Code`.Decoder.AMD64.instruction(section.bytes, at: offset, address: at) { image.relocations[$0] }
            }
            guard let instruction = decoded else {
                isComplete = false
                break
            }
            switch instruction.control {
            case .jump(let target), .branch(let target, _, _):
                if case .address(let address) = target { leaders.insert(address) }
                leaders.insert(instruction.next)

            case .jumpValue, .end, .trap: leaders.insert(instruction.next)
            case .next, .call, .callValue: break
            }
            instructions.append(instruction)
            at = instruction.next
        }
        self.init(
            instructions: instructions,
            positions: Dictionary(uniqueKeysWithValues: instructions.enumerated().map { ($1.address, $0) }),
            leaders: leaders,
            isComplete: isComplete,
            limits: Set(
                instructions.lazy.flatMap(\.effects).compactMap { effect in
                    if case .compare(_, let limit) = effect, limit > 0, limit <= `Object Code`.Bound.largest { limit } else { nil }
                }
            ).sorted()
        )
    }

    func isGuard(_ address: UInt64?) -> Bool {
        guard let address, let position = positions[address] else { return false }
        for instruction in instructions[position...] {
            switch instruction.control {
            case .next: continue
            case .call(.symbol(let name, _)): return name.hasSuffix("__stack_chk_fail")
            default: return false
            }
        }
        return false
    }

    func endsInTrap(from address: UInt64) -> Bool {
        guard var position = positions[address] else { return false }
        while position < instructions.count {
            switch instructions[position].control {
            case .trap: return true
            case .next, .call: position += 1
            default: return false
            }
        }
        return true
    }
}
