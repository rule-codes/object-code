internal import Intel_SDM

extension `Object Code`.Decoder {
    internal struct AMD64 {
        let instruction: Intel.SDM.Instruction
        let start: UInt64
        let next: UInt64
        let relocations: [(field: UInt64, relocation: `Object Code`.Image.Relocation)]
        var prefixes: Set<UInt8> = []
        var rex: UInt8 = 0
        var isVEX = false
        var vector: Int = 0
        var place: `Object Code`.Address?
        var isIndirect = false
        var immediate: Int64 = 0
        var effects: [`Object Code`.Effect] = []
        var control: `Object Code`.Instruction.Control = .next
    }
}

extension `Object Code`.Decoder.AMD64 {
    static func instruction(
        _ code: [UInt8],
        at offset: Int,
        address: UInt64,
        relocation: (UInt64) -> `Object Code`.Image.Relocation?
    ) -> `Object Code`.Instruction? {
        guard let instruction = Intel.SDM.Instruction(decoding: code, at: Ordinal(UInt(offset))) else { return nil }
        let length = Int(bitPattern: instruction.length)
        let next = address &+ UInt64(length)
        let held = (1..<max(length, 2)).compactMap { position -> (field: UInt64, relocation: `Object Code`.Image.Relocation)? in
            relocation(address &+ UInt64(position)).map { (address &+ UInt64(position), $0) }
        }
        var decoder = Self(instruction: instruction, start: address, next: next, relocations: held)
        decoder.operands(Array(code[offset..<(offset + length)]))
        decoder.decode()
        return `Object Code`.Instruction(address: address, length: length, effects: decoder.effects, control: decoder.control)
    }

    private static let legacy: Set<UInt8> = [0xF0, 0xF2, 0xF3, 0x2E, 0x36, 0x3E, 0x26, 0x64, 0x65, 0x66, 0x67]

    private func integer(_ bytes: ArraySlice<UInt8>) -> Int64 {
        guard let last = bytes.last else { return 0 }
        return bytes.dropLast().reversed().reduce(Int64(Int8(bitPattern: last))) { $0 << 8 | Int64($1) }
    }

    private mutating func operands(_ bytes: [UInt8]) {
        var at = 0
        while at < bytes.count, Self.legacy.contains(bytes[at]) {
            prefixes.insert(bytes[at])
            at += 1
        }
        guard at < bytes.count else { return }
        if bytes[at] & 0xF0 == 0x40 {
            rex = bytes[at]
            at += 1
        }
        switch bytes[at] {
        case 0xC5:
            isVEX = true
            rex = bytes[at + 1] & 0x80 == 0 ? 4 : 0
            vector = Int(~bytes[at + 1] >> 3 & 0xF)
            at += 3

        case 0xC4:
            isVEX = true
            rex = ~bytes[at + 1] >> 5 & 7 | bytes[at + 2] >> 4 & 8
            vector = Int(~bytes[at + 2] >> 3 & 0xF)
            at += 4

        case 0x62:
            isVEX = true
            rex = ~bytes[at + 1] >> 5 & 7 | bytes[at + 2] >> 4 & 8
            vector = Int(~bytes[at + 2] >> 3 & 0xF)
            at += 5

        default:
            at += [.primary: 1, .escape0F: 2][instruction.map] ?? 3
        }
        guard let modRM = instruction.modRM else {
            immediate = integer(bytes[min(at, bytes.count)...])
            return
        }
        at += 1
        let mode = modRM >> 6
        guard mode != 3 else {
            immediate = integer(bytes[min(at, bytes.count)...])
            return
        }
        var place = `Object Code`.Address()
        var width = [0, 1, 4][Int(mode)]
        var isRelative = false
        if modRM & 7 == 4 {
            let sib = bytes[at]
            at += 1
            let index = Int(sib >> 3 & 7 | (rex & 2) << 2)
            if index != 4 {
                place.index = .general(index)
                place.scale = 1 << Int64(sib >> 6)
            }
            if mode == 0, sib & 7 == 5 { width = 4 } else { place.base = .general(Int(sib & 7 | (rex & 1) << 3)) }
        } else if mode == 0, modRM & 7 == 5 {
            width = 4
            isRelative = true
        } else {
            place.base = .general(Int(modRM & 7 | (rex & 1) << 3))
        }
        let field = start &+ UInt64(at)
        place.displacement = integer(bytes[at..<(at + width)])
        at += width
        if let relocation = relocations.first(where: { $0.field == field })?.relocation {
            let bias = isRelative ? Int64(bitPattern: next &- field) : 0
            place.displacement = 0
            place.target = Self.moved(relocation.target, by: bias)
            isIndirect = relocation.isIndirect
        } else if isRelative {
            place.target = .address(next &+ UInt64(bitPattern: place.displacement))
            place.displacement = 0
        }
        if !prefixes.isDisjoint(with: [0x64, 0x65]) { place = `Object Code`.Address(target: .symbol("thread", 0)) }
        self.place = place
        immediate = integer(bytes[min(at, bytes.count)...])
    }

    private static func moved(_ target: `Object Code`.Target, by bias: Int64) -> `Object Code`.Target {
        switch target {
        case .address(let address): .address(address &+ UInt64(bitPattern: bias))
        case .symbol(let name, let addend): .symbol(name, addend &+ bias)
        }
    }
}

extension `Object Code`.Decoder.AMD64 {
    private var opcode: UInt8 { instruction.opcode }
    private var selector: Int { Int((instruction.modRM ?? 0) >> 3 & 7) }
    private var isWide: Bool { rex & 8 != 0 }
    private var size: Int { isWide ? 8 : (prefixes.contains(0x66) ? 2 : 4) }

    private func general(_ index: Int, isByte: Bool) -> `Object Code`.Location {
        .general(isByte && rex == 0 && index >= 4 && index < 8 ? index - 4 : index)
    }

    private func register(isByte: Bool = false) -> `Object Code`.Location {
        general(selector | Int(rex & 4) << 1, isByte: isByte)
    }

    private func operand(isByte: Bool = false) -> `Object Code`.Location {
        general(Int((instruction.modRM ?? 0) & 7 | (rex & 1) << 3), isByte: isByte)
    }

    private var lanes: [`Object Code`.Location] {
        let index = selector | Int(rex & 4) << 1
        return [.low(index), .high(index)]
    }

    private var operandLanes: [`Object Code`.Location] {
        let index = Int((instruction.modRM ?? 0) & 7 | (rex & 1) << 3)
        return [.low(index), .high(index)]
    }

    private var encoded: `Object Code`.Location { .general(Int(opcode & 7 | (rex & 1) << 3)) }

    private mutating func read(isByte: Bool = false, width: Int? = nil) -> `Object Code`.Location {
        guard let place else { return isByte ? low(operand(isByte: true), as: .left) : operand() }
        if isIndirect {
            effects.append(.address(.scratch, place))
        } else {
            effects.append(.load([.scratch], place, width: width ?? (isByte ? 1 : size)))
        }
        return .scratch
    }

    private mutating func low(_ location: `Object Code`.Location, as copy: `Object Code`.Location) -> `Object Code`.Location {
        effects.append(.byte(copy, location))
        return copy
    }

    private mutating func source(isByte: Bool) -> `Object Code`.Location {
        isByte ? low(register(isByte: true), as: .right) : register()
    }

    private mutating func readLanes(width: Int = 16) -> [`Object Code`.Location] {
        guard let place else { return operandLanes }
        effects.append(.constant(.other, 0))
        effects.append(.load(width == 16 ? [.scratch, .other] : [.scratch], place, width: width))
        return [.scratch, .other]
    }

    private mutating func write(_ value: `Object Code`.Location, isByte: Bool = false, width: Int? = nil) {
        let width = width ?? (isByte ? 1 : size)
        if let place {
            effects.append(.store([value], place, width: width))
        } else {
            put(value, into: operand(isByte: isByte), width: width)
        }
    }

    private mutating func put(_ value: `Object Code`.Location, into: `Object Code`.Location, width: Int) {
        switch width {
        case 8: effects.append(.move(into, value))
        case 4: effects.append(.narrow(into, value))
        case 1: effects.append(.insert(into, value))
        default: effects.append(.mix(into, [into, value]))
        }
    }

    private mutating func push(_ value: `Object Code`.Location) {
        effects.append(.offset(.general(4), .general(4), -8))
        effects.append(.store([value], `Object Code`.Address(base: .general(4)), width: 8))
    }

    private mutating func pop(_ into: `Object Code`.Location) {
        effects.append(.load([.scratch], `Object Code`.Address(base: .general(4)), width: 8))
        effects.append(.offset(.general(4), .general(4), 8))
        effects.append(.move(into, .scratch))
    }

    private func destination() -> `Object Code`.Target {
        if let held = relocations.last { return Self.moved(held.relocation.target, by: Int64(bitPattern: next &- held.field)) }
        return .address(next &+ UInt64(bitPattern: immediate))
    }

    private mutating func decode() {
        if isVEX { return vex() }
        switch instruction.map {
        case .primary: primary()
        case .escape0F: escape()
        default: extended()
        }
    }
}

extension `Object Code`.Decoder.AMD64 {
    private mutating func arithmetic(_ operation: Int, _ left: `Object Code`.Location, _ right: `Object Code`.Location?, width: Int) -> `Object Code`.Location? {
        let inputs = [left] + (right.map { [$0] } ?? [])
        if right == left, operation == 6 || operation == 5 || operation == 3 {
            let result: [`Object Code`.Location] = operation == 3 ? [.flags] : []
            effects.append(.mix(.other, result))
            if operation != 3 {
                effects.append(.constant(.other, 0))
                effects.append(.mix(.flags, []))
            }
            return .other
        }
        if operation == 7 {
            effects.append(.mix(.flags, inputs))
            effects.append(right.map { .order(left, $0) } ?? .compare(left, immediate))
            return nil
        }
        let isCarrying = operation == 2 || operation == 3
        let value: `Object Code`.Effect
        switch (operation, right) {
        case (0, nil) where width >= 4: value = .offset(.other, left, immediate)
        case (5, nil) where width >= 4: value = .offset(.other, left, 0 &- immediate)
        case (0, .some(let right)) where width == 8: value = .sum(.other, left, right)
        case (5, .some(let right)) where width == 8: value = .difference(.other, left, right)
        case (1, _) where width == 8, (4, _) where width == 8: value = .mask(.other, inputs)
        default: value = .mix(.other, isCarrying ? inputs + [.flags] : inputs)
        }
        effects.append(value)
        if operation == 4, right == nil, immediate >= 0 { effects.append(.bound(.other, immediate + 1)) }
        effects.append(.mix(.flags, isCarrying ? inputs + [.flags] : inputs))
        return .other
    }

    private mutating func primary() {
        let isByte = opcode & 1 == 0
        switch opcode {
        case 0x00...0x3F:
            let operation = Int(opcode >> 3)
            let width = isByte ? 1 : size
            switch opcode & 7 {
            case 0, 1:
                let left = read(isByte: isByte)
                let right = source(isByte: isByte)
                let isSame = place == nil && operand(isByte: isByte) == register(isByte: isByte)
                if let result = arithmetic(operation, left, isSame ? left : right, width: width) { write(result, isByte: isByte) }

            case 2, 3:
                let right = read(isByte: isByte)
                let left = source(isByte: isByte)
                if let result = arithmetic(operation, left, right, width: width) {
                    put(result, into: register(isByte: isByte), width: width)
                }

            default:
                let left = isByte ? low(.general(0), as: .left) : .general(0)
                if let result = arithmetic(operation, left, nil, width: width) { put(result, into: .general(0), width: width) }
            }

        case 0x50...0x57: push(encoded)
        case 0x58...0x5F: pop(encoded)

        case 0x63:
            let value = read(width: 4)
            effects.append(.narrow(register(), value))

        case 0x68, 0x6A:
            effects.append(.constant(.scratch, immediate))
            push(.scratch)

        case 0x69, 0x6B:
            let value = read()
            effects.append(.mix(register(), [value]))
            effects.append(.mix(.flags, [register()]))

        case 0x70...0x7F: control = .branch(destination(), on: [.flags], when: `Object Code`.Condition(amd64: opcode))

        case 0x80, 0x81, 0x83:
            let left = read(isByte: opcode == 0x80)
            let width = opcode == 0x80 ? 1 : size
            if let result = arithmetic(selector, left, nil, width: width) { write(result, isByte: opcode == 0x80) }

        case 0x84, 0x85:
            let left = read(isByte: isByte)
            effects.append(.mix(.flags, [left, source(isByte: isByte)]))

        case 0x86, 0x87:
            let left = read(isByte: isByte)
            effects.append(.move(.other, left))
            write(register(isByte: isByte), isByte: isByte)
            put(.other, into: register(isByte: isByte), width: isByte ? 1 : size)

        case 0x88, 0x89: write(source(isByte: isByte), isByte: isByte)

        case 0x8A, 0x8B:
            let value = read(isByte: isByte)
            put(value, into: register(isByte: isByte), width: isByte ? 1 : (isIndirect ? 8 : size))

        case 0x8D:
            guard let place else { return }
            effects.append(.address(isWide ? register() : .scratch, place))
            if !isWide { effects.append(.narrow(register(), .scratch)) }

        case 0x8F: pop(operand())
        case 0x90: break

        case 0x91...0x97:
            effects.append(.move(.other, encoded))
            effects.append(.move(encoded, .general(0)))
            effects.append(.move(.general(0), .other))

        case 0x98: effects.append(.mix(.general(0), [.general(0)]))
        case 0x99: effects.append(.mix(.general(2), [.general(0)]))

        case 0xA4, 0xA5, 0xAA, 0xAB: string()
        case 0xA8: effects.append(.mix(.flags, [low(.general(0), as: .left)]))
        case 0xA9: effects.append(.mix(.flags, [.general(0)]))
        case 0xB0...0xB7: put(.zero, into: general(Int(opcode & 7 | (rex & 1) << 3), isByte: true), width: 1)

        case 0xB8...0xBF:
            if let relocation = relocations.first?.relocation {
                effects.append(.address(encoded, `Object Code`.Address(target: relocation.target)))
            } else {
                effects.append(.constant(encoded, isWide ? immediate : immediate & 0xFFFF_FFFF))
            }

        case 0xC0, 0xC1, 0xD0...0xD3:
            let value = read(isByte: isByte)
            var inputs = opcode >= 0xD2 ? [value, .general(1)] : [value]
            if selector == 2 || selector == 3 { inputs.append(.flags) }
            let isScale = selector == 4 && opcode < 0xD2 && !isByte
            effects.append(isScale ? .scale(.other, value, 1 << (opcode == 0xD1 ? 1 : immediate & 63)) : .mix(.other, inputs))
            effects.append(.mix(.flags, inputs))
            write(.other, isByte: isByte)

        case 0xC2, 0xC3: control = .end

        case 0xC6, 0xC7:
            if let relocation = relocations.first(where: { $0.field == next &- 4 })?.relocation {
                effects.append(.address(.other, `Object Code`.Address(target: relocation.target)))
            } else {
                effects.append(.constant(.other, immediate))
            }
            if place == nil, !isByte, size == 4 {
                effects.append(.move(operand(), .other))
            } else {
                write(.other, isByte: isByte)
            }

        case 0xC9:
            effects.append(.move(.general(4), .general(5)))
            pop(.general(5))

        case 0xCC, 0xF4: control = .trap
        case 0xE8: control = .call(destination())
        case 0xE9, 0xEB: control = .jump(destination())
        case 0xE3: control = .branch(destination(), on: [.general(1)])
        case 0xF6, 0xF7: unary(isByte: isByte)
        case 0xFC, 0xFD, 0xF5, 0xF8, 0xF9: break
        case 0xFE, 0xFF: group(isByte: isByte)
        case 0xD8...0xDF: break
        default: effects.append(.unknown([register(), operand()]))
        }
    }

    private mutating func string() {
        let isRepeated = prefixes.contains(0xF3) || prefixes.contains(0xF2)
        if isRepeated { effects.append(.time([.general(1)])) }
        let isCopy = opcode < 0xA8
        if isCopy { effects.append(.load([.scratch], `Object Code`.Address(base: .general(6), index: isRepeated ? .general(1) : nil), width: 8)) }
        let value = isCopy ? `Object Code`.Location.scratch : .general(0)
        effects.append(.store([value], `Object Code`.Address(base: .general(7), index: isRepeated ? .general(1) : nil), width: 8))
        for register in isCopy ? [6, 7] : [7] { effects.append(.sum(.general(register), .general(register), .general(1))) }
        if isRepeated { effects.append(.constant(.general(1), 0)) }
    }

    private mutating func unary(isByte: Bool) {
        let value = read(isByte: isByte)
        switch selector {
        case 0, 1: effects.append(.mix(.flags, [value]))

        case 2, 3:
            effects.append(.mix(.other, [value]))
            if selector == 3 { effects.append(.mix(.flags, [value])) }
            write(.other, isByte: isByte)

        case 4, 5:
            effects.append(.mix(.other, [.general(0), value]))
            effects.append(.mix(.general(0), [.other]))
            if !isByte { effects.append(.mix(.general(2), [.other])) }
            effects.append(.mix(.flags, [.other]))

        default:
            let inputs = isByte ? [.general(0), value] : [.general(0), .general(2), value]
            effects.append(.time(inputs))
            effects.append(.mix(.other, inputs))
            effects.append(.mix(.general(0), [.other]))
            if !isByte { effects.append(.mix(.general(2), [.other])) }
            effects.append(.mix(.flags, [.other]))
        }
    }

    private mutating func group(isByte: Bool) {
        switch selector {
        case 0, 1:
            let value = read(isByte: isByte)
            effects.append(!isByte && size >= 4 ? .offset(.other, value, selector == 0 ? 1 : -1) : .mix(.other, [value]))
            effects.append(.mix(.flags, [value]))
            write(.other, isByte: isByte)

        case 2, 3: control = .callValue(whole())
        case 4, 5: control = .jumpValue(whole())
        default: push(whole())
        }
    }

    private mutating func whole() -> `Object Code`.Location { read(width: 8) }
}

extension `Object Code`.Decoder.AMD64 {
    private mutating func escape() {
        let isByte = opcode & 1 == 0
        switch opcode {
        case 0x0B: control = .trap
        case 0x05: effects.append(.mix(.general(0), []))
        case 0x0D, 0x18...0x1F, 0xAE: break

        case 0x10, 0x28, 0x6F, 0x12, 0x16:
            let isPartial = opcode == 0x10 && !prefixes.isDisjoint(with: [0xF2, 0xF3])
            let isHalf = opcode == 0x12 || opcode == 0x16
            let value = readLanes(width: isPartial ? (prefixes.contains(0xF3) ? 4 : 8) : (isHalf ? 8 : 16))
            if isHalf {
                let from = place == nil && opcode == 0x12 ? value[1] : value[0]
                effects.append(.move(lanes[opcode == 0x12 ? 0 : 1], from))
            } else {
                effects.append(.move(lanes[0], value[0]))
                if !isPartial || place != nil { effects.append(.move(lanes[1], value[1])) }
            }

        case 0x11, 0x29, 0x7F, 0x2B, 0xE7:
            let isPartial = opcode == 0x11 && !prefixes.isDisjoint(with: [0xF2, 0xF3])
            if let place {
                let width = isPartial ? (prefixes.contains(0xF3) ? 4 : 8) : 16
                effects.append(.store(isPartial ? [lanes[0]] : lanes, place, width: width))
            } else {
                for lane in 0..<(isPartial ? 1 : 2) { effects.append(.move(operandLanes[lane], lanes[lane])) }
            }

        case 0x13, 0x17:
            if let place { effects.append(.store([lanes[opcode == 0x13 ? 0 : 1]], place, width: 8)) }

        case 0xD6:
            if let place {
                effects.append(.store([lanes[0]], place, width: 8))
            } else {
                effects.append(.move(operandLanes[0], lanes[0]))
                effects.append(.constant(operandLanes[1], 0))
            }

        case 0x6E:
            let value = read(width: isWide ? 8 : 4)
            effects.append(isWide ? .move(lanes[0], value) : .mix(lanes[0], [value]))
            effects.append(.constant(lanes[1], 0))

        case 0x7E:
            if prefixes.contains(0xF3) {
                let value = readLanes(width: 8)
                effects.append(.move(lanes[0], value[0]))
                effects.append(.constant(lanes[1], 0))
            } else {
                write(lanes[0], width: isWide ? 8 : 4)
            }

        case 0x6C, 0x14:
            let value = readLanes()
            effects.append(.move(lanes[1], value[0]))

        case 0x6D, 0x15:
            let value = readLanes()
            effects.append(.move(.scratch, value[1]))
            effects.append(.move(lanes[0], lanes[1]))
            effects.append(.move(lanes[1], .scratch))

        case 0x2A:
            let value = read()
            effects.append(.mix(lanes[0], [lanes[0], value]))

        case 0x2C, 0x2D:
            let value = readLanes(width: 8)
            effects.append(.mix(register(), [value[0]]))

        case 0x2E, 0x2F:
            let value = readLanes(width: 8)
            effects.append(.mix(.flags, [value[0], lanes[0]]))

        case 0x50, 0xD7: effects.append(.mix(register(), operandLanes))

        case 0x40...0x4F:
            let value = read()
            effects.append(size == 8 ? .choose(register(), [register(), value], by: [.flags]) : .mix(register(), [register(), value, .flags]))

        case 0x80...0x8F: control = .branch(destination(), on: [.flags], when: `Object Code`.Condition(amd64: opcode))

        case 0x90...0x9F:
            effects.append(.mix(.other, [.flags]))
            write(.other, isByte: true)

        case 0xA2:
            for index in 0..<4 { effects.append(.mix(.general(index), [])) }

        case 0x31: for index in [0, 2] { effects.append(.mix(.general(index), [])) }

        case 0xA3, 0xAB, 0xB3, 0xBB, 0xBA:
            let value = read()
            let inputs = opcode == 0xBA ? [value] : [value, register()]
            effects.append(.mix(.flags, inputs))
            if opcode != 0xA3, opcode != 0xBA || selector != 4 {
                effects.append(.mix(.other, inputs))
                write(.other)
            }

        case 0xA4, 0xA5, 0xAC, 0xAD:
            let value = read()
            effects.append(.mix(.other, opcode & 1 == 1 ? [value, register(), .general(1)] : [value, register()]))
            effects.append(.mix(.flags, [.other]))
            write(.other)

        case 0xAF, 0xBC, 0xBD, 0xB8:
            let value = read()
            effects.append(.mix(register(), opcode == 0xB8 ? [value] : [register(), value]))
            effects.append(.mix(.flags, [register()]))

        case 0xB0, 0xB1:
            let value = read(isByte: isByte)
            effects.append(.mix(.flags, [value, .general(0)]))
            effects.append(.move(.other, value))
            write(register(isByte: isByte), isByte: isByte)
            put(.other, into: .general(0), width: isByte ? 1 : size)

        case 0xB6, 0xB7, 0xBE, 0xBF:
            let value = read(isByte: isByte, width: isByte ? 1 : 2)
            effects.append(.mix(.other, [value]))
            if opcode < 0xB8 { effects.append(.narrow(.other, value)) }
            effects.append(.move(register(), .other))
            if opcode < 0xB8 { effects.append(.bound(register(), isByte ? 256 : 65536)) }

        case 0xC0, 0xC1:
            let value = read(isByte: isByte)
            effects.append(.mix(.other, [value, register(isByte: isByte)]))
            effects.append(.mix(.flags, [.other]))
            put(value, into: register(isByte: isByte), width: isByte ? 1 : size)
            write(.other, isByte: isByte)

        case 0xC7:
            if let place, selector == 1 {
                effects.append(.load([.general(0), .general(2)], place, width: 16))
                effects.append(.store([.general(3), .general(1)], place, width: 16))
                effects.append(.mix(.flags, [.general(0), .general(2)]))
            } else {
                effects.append(.mix(operand(), []))
                effects.append(.mix(.flags, []))
            }

        case 0xC8...0xCF: effects.append(.mix(encoded, [encoded]))

        case 0xEF, 0x57:
            if place == nil, lanes == operandLanes {
                for lane in lanes { effects.append(.constant(lane, 0)) }
            } else {
                lanewise()
            }

        case 0xD4, 0xFB, 0xDB, 0xDF, 0xEB, 0x54, 0x55, 0x56, 0xF4: lanewise()

        default:
            let value = readLanes()
            if opcode == 0x5E || opcode == 0x51 { effects.append(.time(opcode == 0x51 ? value : value + lanes)) }
            packed(value)
        }
    }

    private mutating func lanewise() {
        let value = readLanes()
        for lane in 0..<2 { effects.append(.mix(lanes[lane], [lanes[lane], value[lane]])) }
    }

    private mutating func packed(_ value: [`Object Code`.Location]) {
        let isShuffle = opcode == 0x70 && instruction.map == .escape0F
        let isImmediateShift = (0x71...0x73).contains(opcode) && instruction.map == .escape0F
        let into = isImmediateShift ? operandLanes : lanes
        effects.append(.mix(.scratch, isShuffle || isImmediateShift ? value : lanes + value))
        for lane in into { effects.append(.mix(lane, [.scratch])) }
    }

    private mutating func extended() {
        let isGeneral = instruction.map == .escape0F38 && opcode >= 0xF0
        if isGeneral {
            if opcode == 0xF1, !prefixes.contains(0xF2), place != nil {
                write(register())
            } else {
                let value = read()
                effects.append(.mix(register(), [register(), value, .flags]))
                effects.append(.mix(.flags, [register()]))
            }
            return
        }
        if instruction.map == .escape0F3A, (0x14...0x17).contains(opcode) {
            effects.append(.mix(.other, lanes))
            write(.other, width: isWide ? 8 : 4)
            return
        }
        if instruction.map == .escape0F3A, opcode == 0x20 || opcode == 0x22 {
            let value = read()
            for lane in lanes { effects.append(.mix(lane, [lane, value])) }
            return
        }
        let value = readLanes()
        if instruction.map == .escape0F38, opcode == 0x17 {
            effects.append(.mix(.flags, lanes + value))
        } else {
            packed(value)
        }
    }

    private mutating func vex() {
        let isGeneral = (instruction.map == .escape0F38 && opcode >= 0xF2 && opcode <= 0xF7) || (instruction.map == .escape0F3A && opcode == 0xF0)
        if isGeneral {
            let value = read(width: isWide ? 8 : 4)
            effects.append(.mix(.other, [value, .general(vector), .general(2)]))
            effects.append(.mix(opcode == 0xF3 ? .general(vector) : register(), [.other]))
            if opcode == 0xF6 { effects.append(.mix(.general(vector), [.other])) }
            effects.append(.mix(.flags, [.flags, .other]))
            return
        }
        guard instruction.modRM != nil else { return }
        let isStore = instruction.map == .escape0F && [0x11, 0x13, 0x17, 0x29, 0x2B, 0x7F, 0xD6, 0xE7].contains(opcode)
        if isStore, let place {
            effects.append(.mix(.scratch, lanes))
            effects.append(.store([.scratch], place, width: 32))
            return
        }
        if instruction.map == .escape0F, opcode == 0x7E, !prefixes.contains(0xF3) {
            write(lanes[0], width: isWide ? 8 : 4)
            return
        }
        let value = readLanes(width: 32)
        let inputs = value + [.low(vector), .high(vector)] + lanes
        if instruction.map == .escape0F, opcode == 0x5E { effects.append(.time(inputs)) }
        if instruction.map == .escape0F, opcode == 0xD7 || opcode == 0x50 {
            effects.append(.mix(register(), operandLanes))
            return
        }
        effects.append(.mix(.scratch, inputs))
        for lane in isStore ? operandLanes : lanes { effects.append(.mix(lane, [.scratch])) }
        effects.append(.mix(.flags, [.flags, .scratch]))
    }
}
