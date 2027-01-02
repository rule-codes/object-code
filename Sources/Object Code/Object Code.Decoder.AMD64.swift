internal import Intel_SDM

extension `Object Code`.Decoder {
    internal struct AMD64 {
        let instruction: Intel.SDM.Instruction
        let next: UInt64
        let relocations: [(field: UInt64, relocation: `Object Code`.Image.Relocation)]
        var rest: ArraySlice<UInt8>
        var prefixes: Set<UInt8> = []
        var rex: UInt8 = 0
        var isVEX = false
        var isEVEX = false
        var implied: UInt8 = 0
        var mask = 0
        var upper = (register: 0, operand: 0)
        var vector: Int = 0
        var width: Int = 16
        var unit: Int64 = 1
        var place: `Object Code`.Address?
        var isIndirect = false
        var immediate: Int64 = 0
        var effects: [`Object Code`.Effect] = []
        var control: `Object Code`.Instruction.Control = .next
    }
}

extension `Object Code`.Decoder.AMD64 {
    static func instruction(
        taking rest: inout ArraySlice<UInt8>,
        of code: [UInt8],
        at address: UInt64,
        relocation: (UInt64) -> `Object Code`.Image.Relocation?
    ) -> `Object Code`.Instruction? {
        guard let instruction = Intel.SDM.Instruction(decoding: code, at: Ordinal(UInt(bitPattern: rest.startIndex))) else { return nil }
        let bytes = rest.prefix(max(1, Int(bitPattern: instruction.length)))
        let origin = address &- UInt64(truncatingIfNeeded: rest.startIndex)
        rest = rest.dropFirst(bytes.count)
        let held = bytes.indices.dropFirst().compactMap { position -> (field: UInt64, relocation: `Object Code`.Image.Relocation)? in
            let field = origin &+ UInt64(truncatingIfNeeded: position)
            return relocation(field).map { (field, $0) }
        }
        let next = origin &+ UInt64(truncatingIfNeeded: bytes.endIndex)
        var decoder = Self(instruction: instruction, next: next, relocations: held, rest: bytes)
        decoder.operands()
        decoder.decode()
        return `Object Code`.Instruction(address: address, next: next, effects: decoder.effects, control: decoder.control)
    }

    private static let legacy: Set<UInt8> = [0xF0, 0xF2, 0xF3, 0x2E, 0x36, 0x3E, 0x26, 0x64, 0x65, 0x66, 0x67]

    private static func integer(_ bytes: ArraySlice<UInt8>) -> Int64 {
        guard let last = bytes.last else { return 0 }
        return bytes.dropLast().reversed().reduce(Int64(Int8(bitPattern: last))) { $0 << 8 | Int64($1) }
    }

    private mutating func byte() -> UInt8 {
        defer { rest = rest.dropFirst() }
        return UInt8(truncatingIfNeeded: Self.integer(rest.prefix(1)))
    }

    private mutating func operands() {
        header()
        if let modRM = instruction.modRM {
            _ = byte()
            if modRM >> 6 != 3 { place = memory(modRM) }
        }
        immediate = Self.integer(rest)
    }

    private mutating func header() {
        prefixes = Set(rest.prefix(while: Self.legacy.contains))
        rest = rest.drop(while: Self.legacy.contains)
        if let first = rest.first, first & 0xF0 == 0x40 { rex = byte() }
        let first = byte()
        switch first {
        case 0xC5:
            let payload = byte()
            isVEX = true
            rex = payload & 0x80 == 0 ? 4 : 0
            vector = Int(~payload >> 3 & 0xF)
            width = 16 << Int(payload >> 2 & 1)
            implied = payload & 3
            rest = rest.dropFirst()

        case 0xC4, 0x62:
            let payload = (byte(), byte())
            isVEX = true
            rex = ~payload.0 >> 5 & 7 | payload.1 >> 4 & 8
            vector = Int(~payload.1 >> 3 & 0xF)
            implied = payload.1 & 3
            if first == 0xC4 {
                width = 16 << Int(payload.1 >> 2 & 1)
            } else {
                let last = byte()
                isEVEX = true
                mask = Int(last & 7)
                upper = (Int(~payload.0 & 0x10), Int(~payload.0 >> 2 & 0x10))
                vector |= Int(~last & 8) << 1
                width = 16 << Int(last >> 5 & 3)
                let element = Tuple.element(map: instruction.map, prefix: implied, opcode: opcode, isWide: isWide)
                unit = Tuple(map: instruction.map, prefix: implied, opcode: opcode)
                    .size(vector: Int64(width), element: element, isWide: isWide, isBroadcast: last & 0x10 != 0)
            }
            rest = rest.dropFirst()

        default: rest = rest.dropFirst(instruction.map == .primary ? 0 : instruction.map == .escape0F ? 1 : 2)
        }
        prefixes.formUnion(Self.implied(implied))
    }

    private static func implied(_ payload: UInt8) -> [UInt8] {
        switch payload & 3 {
        case 1: [0x66]
        case 2: [0xF3]
        case 3: [0xF2]
        default: []
        }
    }

    private mutating func memory(_ modRM: UInt8) -> `Object Code`.Address {
        let mode = modRM >> 6
        var place = `Object Code`.Address()
        var isLong = mode == 2
        var isRelative = false
        if modRM & 7 == 4 {
            let sib = byte()
            let index = Int(sib >> 3 & 7 | (rex & 2) << 2)
            if isIndexedByVector {
                effects.append(.mix(.left, `Object Code`.Location.Lanes(register: index | vector & 16).all + elements))
                place.index = .left
                place.scale = 1 << Int64(sib >> 6)
            } else if index != 4 {
                place.index = .general(index)
                place.scale = 1 << Int64(sib >> 6)
            }
            if mode == 0, sib & 7 == 5 { isLong = true } else { place.base = .general(Int(sib & 7 | (rex & 1) << 3)) }
        } else if mode == 0, modRM & 7 == 5 {
            isLong = true
            isRelative = true
        } else {
            place.base = .general(Int(modRM & 7 | (rex & 1) << 3))
        }
        let field = next &- UInt64(truncatingIfNeeded: rest.count)
        let width = isLong ? 4 : mode == 1 ? 1 : 0
        place.displacement = Self.integer(rest.prefix(width)) &* (isLong ? 1 : unit)
        rest = rest.dropFirst(width)
        if let relocation = relocations.first(where: { $0.field == field })?.relocation {
            let bias = isRelative ? Int64(bitPattern: next &- field) : 0
            place.displacement = 0
            place.target = Self.moved(relocation.target, by: bias)
            isIndirect = relocation.isIndirect
        } else if isRelative {
            place.target = .address(next &+ UInt64(bitPattern: place.displacement))
            place.displacement = 0
        }
        return segmented(place)
    }

    private func segmented(_ place: `Object Code`.Address) -> `Object Code`.Address {
        prefixes.isDisjoint(with: [0x64, 0x65]) ? place : `Object Code`.Address(target: .symbol("thread", 0))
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
    private var modRM: UInt8 { instruction.modRM ?? 0 }
    private var selector: Int { Int(modRM >> 3 & 7) }
    private var isWide: Bool { rex & 8 != 0 }
    private var size: Int { isWide ? 8 : (prefixes.contains(0x66) ? 2 : 4) }

    private func general(_ index: Int, isByte: Bool) -> `Object Code`.Location {
        .general(isByte && rex == 0 && index >= 4 && index < 8 ? index - 4 : index)
    }

    private func register(isByte: Bool = false) -> `Object Code`.Location {
        general(selector | Int(rex & 4) << 1, isByte: isByte)
    }

    private func operand(isByte: Bool = false) -> `Object Code`.Location {
        general(Int(modRM & 7 | (rex & 1) << 3), isByte: isByte)
    }

    private var lanes: `Object Code`.Location.Lanes {
        `Object Code`.Location.Lanes(register: selector | Int(rex & 4) << 1 | upper.register)
    }

    private var operandLanes: `Object Code`.Location.Lanes {
        `Object Code`.Location.Lanes(register: Int(modRM & 7 | (rex & 1) << 3) | upper.operand)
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

    private mutating func readLanes(width: Int = 16) -> `Object Code`.Location.Lanes {
        guard let place else { return operandLanes }
        effects.append(.constant(.other, 0))
        effects.append(.load(width == 16 ? [.scratch, .other] : [.scratch], place, width: width))
        return `Object Code`.Location.Lanes(low: .scratch, high: .other)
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
        case (1, nil) where width == 8: value = .set(.other, left, bits: immediate)
        case (1, _) where width == 8: value = .mask(.other, inputs)
        case (4, _) where width == 8: value = .common(.other, inputs, mask: right == nil ? immediate : -1)
        case (6, nil) where width >= 4 && immediate > 0 && immediate & (immediate &+ 1) == 0: value = .flip(.other, left, immediate)
        default: value = .mix(.other, isCarrying ? inputs + [.flags] : inputs)
        }
        effects.append(value)
        if operation == 4, right == nil, immediate >= 0 { effects.append(.bound(.other, immediate &+ 1)) }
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

        case 0x6C...0x6F: string()
        case 0x70...0x7F: control = .branch(destination(), on: [.flags], when: `Object Code`.Condition(amd64: opcode))

        case 0x80, 0x81, 0x83:
            let left = read(isByte: opcode == 0x80)
            let width = opcode == 0x80 ? 1 : size
            if let result = arithmetic(selector, left, nil, width: width) { write(result, isByte: opcode == 0x80) }

        case 0x84, 0x85:
            let left = read(isByte: isByte)
            effects.append(.mix(.flags, [left, source(isByte: isByte)]))
            if !isByte, size == 8, place == nil, left == register() { effects.append(.test(left)) }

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

        case 0x9C:
            effects.append(.mix(.scratch, [.flags]))
            push(.scratch)

        case 0x9D:
            pop(.other)
            effects.append(.mix(.flags, [.other]))

        case 0x9E: effects.append(.mix(.flags, [.flags, .general(0)]))
        case 0x9F: effects.append(.mix(.general(0), [.general(0), .flags]))
        case 0xA0...0xA3: absolute(isByte: isByte)
        case 0xA4...0xA7, 0xAA...0xAF: string()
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
            let isShrink = (selector == 5 || selector == 7) && opcode < 0xD2 && !isByte && size >= 4
            let distance = opcode == 0xD1 ? 1 : immediate & (size == 8 ? 63 : 31)
            effects.append(isScale ? .scale(.other, value, 1 << distance) : isShrink ? .shrink(.other, value, by: distance) : .mix(.other, inputs))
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

        case 0xC8: enter()

        case 0xC9:
            effects.append(.move(.general(4), .general(5)))
            pop(.general(5))

        case 0xCC, 0xF4: control = .trap
        case 0xE8: control = .call(destination())
        case 0xE9, 0xEB: control = .jump(destination())

        case 0xD7:
            let index = low(.general(0), as: .left)
            effects.append(.load([.scratch], segmented(`Object Code`.Address(base: .general(3), index: index)), width: 1))
            effects.append(.insert(.general(0), .scratch))

        case 0xE0...0xE2:
            let count = `Object Code`.Location.general(1)
            effects.append(.offset(.scratch, count, -1))
            effects.append(prefixes.contains(0x67) ? .narrow(count, .scratch) : .move(count, .scratch))
            control = .branch(destination(), on: opcode == 0xE2 ? [count] : [count, .flags])

        case 0xE3: control = .branch(destination(), on: [.general(1)])
        case 0xF6, 0xF7: unary(isByte: isByte)
        case 0xFC, 0xFD, 0xF5, 0xF8, 0xF9: break
        case 0xFE, 0xFF: group(isByte: isByte)
        case 0xD8...0xDF: break
        default: effects.append(.unknown([register(), operand()]))
        }
    }

    private mutating func enter() {
        let (stack, frame) = (`Object Code`.Location.general(4), `Object Code`.Location.general(5))
        push(frame)
        effects.append(.move(.left, stack))
        let level = Int(immediate >> 16 & 31)
        for _ in stride(from: 1, to: level, by: 1) {
            effects.append(.offset(frame, frame, -8))
            effects.append(.load([.scratch], `Object Code`.Address(base: frame), width: 8))
            push(.scratch)
        }
        if level > 0 { push(.left) }
        effects.append(.move(frame, .left))
        effects.append(.offset(stack, stack, 0 &- (immediate & 0xFFFF)))
    }

    private mutating func absolute(isByte: Bool) {
        let address = prefixes.contains(0x67) ? immediate & 0xFFFF_FFFF : immediate
        let isThread = !prefixes.isDisjoint(with: [0x64, 0x65])
        place = `Object Code`.Address(
            target: isThread ? .symbol("thread", 0) : relocations.first?.relocation.target ?? .address(UInt64(bitPattern: address))
        )
        if opcode < 0xA2 {
            put(read(isByte: isByte), into: .general(0), width: isByte ? 1 : size)
        } else {
            write(isByte ? low(.general(0), as: .right) : .general(0), isByte: isByte)
        }
    }

    private mutating func string() {
        let isRepeated = prefixes.contains(0xF3) || prefixes.contains(0xF2)
        let (result, count, from, into) = (`Object Code`.Location.general(0), `Object Code`.Location.general(1), `Object Code`.Location.general(6), `Object Code`.Location.general(7))
        let isPort = opcode < 0x70
        let size = opcode & 1 == 0 ? 1 : isPort ? min(size, 4) : size
        let width = isRepeated ? 8 : size
        if isRepeated {
            effects.append(.time([count]))
            effects.append(.extent(.other, count, Int64(size)))
        }
        let source = `Object Code`.Address(base: from, index: isRepeated ? .other : nil)
        let target = `Object Code`.Address(base: into, index: isRepeated ? .other : nil)
        var compared: [`Object Code`.Location] = []
        var moved = [from, into]
        if isPort { effects.append(.unknown([.general(2)])) }
        switch opcode & 0xFE {
        case 0x6C:
            effects.append(.store([.zero], target, width: width))
            moved = [into]

        case 0x6E:
            effects.append(.load([.scratch], source, width: width))
            effects.append(.unknown([.scratch]))
            moved = [from]

        case 0xA4:
            effects.append(.load([.scratch], source, width: width))
            effects.append(.store([.scratch], target, width: width))

        case 0xA6:
            effects.append(.load([.left], source, width: width))
            effects.append(.load([.scratch], target, width: width))
            compared = [.left, .scratch]

        case 0xAA:
            effects.append(.store([result], target, width: width))
            moved = [into]

        case 0xAC:
            effects.append(.load([.scratch], source, width: width))
            put(.scratch, into: result, width: size)
            moved = [from]

        default:
            effects.append(.load([.scratch], target, width: width))
            compared = [size == 1 ? low(result, as: .left) : result, .scratch]
            moved = [into]
        }
        guard isRepeated else {
            if !compared.isEmpty { effects.append(.mix(.flags, compared)) }
            for register in moved { effects.append(.offset(register, register, Int64(size))) }
            return
        }
        if compared.isEmpty {
            effects.append(.scale(.other, count, Int64(size)))
            effects.append(.constant(count, 0))
        } else {
            effects.append(.time(compared))
            effects.append(.mix(.flags, compared + [.flags, count]))
            effects.append(.mix(count, compared + [count]))
            effects.append(.mix(.other, [count]))
        }
        for register in moved { effects.append(.sum(register, register, .other)) }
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
            if selector == 1, place == nil, !isByte, size >= 4 { effects.append(.test(value)) }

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
        case 0x0D, 0x18...0x1F, 0x77, 0xAE: break

        case 0x10, 0x28, 0x6F, 0x12, 0x16:
            let isPartial = opcode == 0x10 && !prefixes.isDisjoint(with: [0xF2, 0xF3])
            let isHalf = opcode == 0x12 || opcode == 0x16
            if isHalf, !prefixes.isDisjoint(with: [0xF2, 0xF3]) {
                spread(readLanes(width: prefixes.contains(0xF2) ? 8 : 16).all, into: lanes)
                return
            }
            let value = readLanes(width: isPartial ? (prefixes.contains(0xF3) ? 4 : 8) : (isHalf ? 8 : 16))
            if isHalf {
                let from = value.lane(isHigh: place == nil && opcode == 0x12)
                effects.append(.move(lanes.lane(isHigh: opcode == 0x16), from))
            } else {
                moveLow(value.low, into: lanes.low, isMerged: isPartial && place == nil && prefixes.contains(0xF3))
                if !isPartial || place != nil { effects.append(.move(lanes.high, value.high)) }
            }

        case 0x11, 0x29, 0x7F, 0x2B, 0xE7:
            let isPartial = opcode == 0x11 && !prefixes.isDisjoint(with: [0xF2, 0xF3])
            if let place {
                let width = isPartial ? (prefixes.contains(0xF3) ? 4 : 8) : 16
                effects.append(.store(isPartial ? [lanes.low] : lanes.all, place, width: width))
            } else {
                moveLow(lanes.low, into: operandLanes.low, isMerged: isPartial && prefixes.contains(0xF3))
                if !isPartial { effects.append(.move(operandLanes.high, lanes.high)) }
            }

        case 0x13, 0x17:
            if let place { effects.append(.store([lanes.lane(isHigh: opcode == 0x17)], place, width: 8)) }

        case 0xD6:
            if let place {
                effects.append(.store([lanes.low], place, width: 8))
            } else {
                effects.append(.move(operandLanes.low, lanes.low))
                effects.append(.constant(operandLanes.high, 0))
            }

        case 0x6E:
            let value = read(width: isWide ? 8 : 4)
            effects.append(isWide ? .move(lanes.low, value) : .mix(lanes.low, [value]))
            effects.append(.constant(lanes.high, 0))

        case 0x7E:
            if prefixes.contains(0xF3) {
                let value = readLanes(width: 8)
                effects.append(.move(lanes.low, value.low))
                effects.append(.constant(lanes.high, 0))
            } else {
                write(lanes.low, width: isWide ? 8 : 4)
            }

        case 0x14 where prefixes.contains(0x66), 0x6C:
            let value = readLanes()
            effects.append(.move(lanes.high, value.low))

        case 0x15 where prefixes.contains(0x66), 0x6D:
            let value = readLanes()
            effects.append(.move(.scratch, value.high))
            effects.append(.move(lanes.low, lanes.high))
            effects.append(.move(lanes.high, .scratch))

        case 0x2A:
            let value = read()
            effects.append(.mix(lanes.low, [lanes.low, value]))

        case 0x2C, 0x2D:
            let value = readLanes(width: 8)
            effects.append(.mix(register(), [value.low]))

        case 0x2E, 0x2F:
            let value = readLanes(width: 8)
            effects.append(.mix(.flags, [value.low, lanes.low]))

        case 0x50, 0xC5, 0xD7: effects.append(.mix(register(), operandLanes.all))
        case 0xC3: write(register())

        case 0xC4:
            let value = read(width: 2)
            for lane in lanes.all { effects.append(.mix(lane, [lane, value])) }

        case 0x40...0x4F:
            let value = read()
            effects.append(size == 8 ? .select(register(), value, or: register(), when: `Object Code`.Condition(amd64: opcode)) : .mix(register(), [register(), value, .flags]))

        case 0x80...0x8F: control = .branch(destination(), on: [.flags], when: `Object Code`.Condition(amd64: opcode))

        case 0x90...0x9F:
            effects.append(.mix(.other, [.flags]))
            write(.other, isByte: true)

        case 0xA2:
            for index in 0..<4 { effects.append(.mix(.general(index), [])) }

        case 0x31...0x33: for index in [0, 2] { effects.append(.mix(.general(index), [])) }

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
            effects.append(.choose(.right, [.other, register(isByte: isByte)], by: [.flags]))
            write(.right, isByte: isByte)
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
                exchange(place)
            } else {
                effects.append(.mix(operand(), []))
                effects.append(.mix(.flags, []))
            }

        case 0xC8...0xCF: effects.append(.mix(encoded, [encoded]))

        case 0xF7: storeSelected()

        case 0xEF, 0x57:
            if place == nil, lanes == operandLanes {
                for lane in lanes.all { effects.append(.constant(lane, 0)) }
            } else {
                lanewise()
            }

        case 0xD4, 0xFB, 0xDB, 0xDF, 0xEB, 0x54, 0x55, 0x56, 0xF4: lanewise()

        default:
            let value = readLanes()
            if opcode == 0x5E || opcode == 0x51 { effects.append(.time(opcode == 0x51 ? value.all : value.all + lanes.all)) }
            packed(value)
        }
    }

    private mutating func exchange(_ place: `Object Code`.Address) {
        effects.append(.load(isWide ? [.scratch, .other] : [.scratch], place, width: isWide ? 16 : 8))
        if !isWide { effects.append(.move(.other, .scratch)) }
        effects.append(.mix(.flags, [.general(0), .general(2), .scratch, .other]))
        effects.append(.choose(.left, [.scratch, .general(3)], by: [.flags]))
        effects.append(.choose(.right, [.other, .general(1)], by: [.flags]))
        if !isWide { effects.append(.mix(.left, [.left, .right])) }
        effects.append(.store(isWide ? [.left, .right] : [.left], place, width: isWide ? 16 : 8))
        effects.append(.move(.general(0), .scratch))
        effects.append(.move(.general(2), .other))
    }

    private mutating func moveLow(_ value: `Object Code`.Location, into: `Object Code`.Location, isMerged: Bool) {
        effects.append(isMerged ? .mix(into, [into, value]) : .move(into, value))
    }

    private mutating func spread(_ inputs: [`Object Code`.Location], into: `Object Code`.Location.Lanes) {
        effects.append(.mix(.scratch, inputs))
        for lane in into.all { effects.append(.mix(lane, [.scratch])) }
    }

    private mutating func lanewise() {
        let value = readLanes()
        effects.append(.mix(lanes.low, [lanes.low, value.low]))
        effects.append(.mix(lanes.high, [lanes.high, value.high]))
    }

    private mutating func packed(_ value: `Object Code`.Location.Lanes) {
        let isShuffle = opcode == 0x70 && instruction.map == .escape0F
        let isImmediateShift = (0x71...0x73).contains(opcode) && instruction.map == .escape0F
        spread(isShuffle || isImmediateShift ? value.all : lanes.all + value.all, into: isImmediateShift ? operandLanes : lanes)
    }

    private var isStringComparison: Bool { instruction.map == .escape0F3A && (0x60...0x63).contains(opcode) }

    private mutating func compareStrings() {
        let value = readLanes()
        let isCounted = opcode < 0x62
        effects.append(.mix(.other, lanes.all + value.all + (isCounted ? [.general(0), .general(2)] : [])))
        let result = opcode & 1 == 1 ? [.general(1)] : `Object Code`.Location.Lanes(register: 0).all
        for location in result + [.flags] { effects.append(.mix(location, [.other])) }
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
            effects.append(.mix(.other, lanes.all))
            write(.other, width: isWide ? 8 : 4)
            return
        }
        if instruction.map == .escape0F3A, opcode == 0x20 || opcode == 0x22 {
            let value = read()
            for lane in lanes.all { effects.append(.mix(lane, [lane, value])) }
            return
        }
        if isStringComparison { return compareStrings() }
        let value = readLanes()
        if instruction.map == .escape0F38, opcode == 0x17 {
            effects.append(.mix(.flags, lanes.all + value.all))
        } else {
            packed(value)
        }
    }
}

extension `Object Code`.Decoder.AMD64 {
    private var isIndexedByVector: Bool {
        guard isVEX, instruction.map == .escape0F38 else { return false }
        return switch opcode {
        case 0x90...0x93: true
        case 0xA0...0xA3, 0xC6, 0xC7: isEVEX
        default: false
        }
    }

    private var vectorLanes: `Object Code`.Location.Lanes { `Object Code`.Location.Lanes(register: vector) }

    private var held: [`Object Code`.Location] { mask == 0 ? [] : [.mask(mask)] }

    private var elements: [`Object Code`.Location] { isEVEX ? held : vectorLanes.all }

    private var isMaskOperation: Bool {
        switch instruction.map {
        case .escape0F: [0x41, 0x42, 0x44, 0x45, 0x46, 0x47, 0x4A, 0x4B, 0x90, 0x91, 0x92, 0x93, 0x98, 0x99].contains(opcode)
        case .escape0F3A: !isEVEX && (0x30...0x33).contains(opcode)
        default: false
        }
    }

    private var writesMask: Bool {
        guard isEVEX else { return false }
        return switch (instruction.map, implied, opcode) {
        case (.escape0F, _, 0x64...0x66), (.escape0F, _, 0x74...0x76), (.escape0F, _, 0xC2): true
        case (.escape0F38, 1...2, 0x26...0x27), (.escape0F38, 1...2, 0x29), (.escape0F38, 1, 0x37), (.escape0F38, 2, 0x39): true
        case (.escape0F38, 1, 0x8F), (.escape0F38, 3, 0x68): true
        case (.escape0F3A, _, 0x1E...0x1F), (.escape0F3A, _, 0x3E...0x3F), (.escape0F3A, _, 0x66...0x67), (.escape0F3A, _, 0xC2): true
        default: false
        }
    }

    private var readsMask: Bool {
        isEVEX && instruction.map == .escape0F38 && implied == 2 && [0x28, 0x2A, 0x38, 0x3A].contains(opcode)
    }

    private var isSelectedStore: Bool { !isEVEX && instruction.map == .escape0F38 && [0x2E, 0x2F, 0x8E].contains(opcode) }

    private var written: Int? {
        switch (instruction.map, implied, opcode) {
        case (.escape0F, _, 0x11): implied < 2 ? width : implied == 2 ? 4 : 8
        case (.escape0F, _, 0x13), (.escape0F, _, 0x17), (.escape0F, _, 0xD6): 8
        case (.escape0F, _, 0x29), (.escape0F, _, 0x2B), (.escape0F, _, 0x7F), (.escape0F, _, 0xE7): width
        case (.evex5, 2, 0x11): 2
        case (.escape0F3A, 1, 0x19), (.escape0F3A, 1, 0x39): 16
        case (.escape0F3A, 1, 0x1B), (.escape0F3A, 1, 0x3B): 32
        case (.escape0F3A, 1, 0x1D): width / 2
        case (.escape0F38, 2, 0x10...0x15), (.escape0F38, 2, 0x20...0x25), (.escape0F38, 2, 0x30...0x35): Int(unit)
        case (.escape0F38, 1, 0x63) where isEVEX, (.escape0F38, 1, 0x8A...0x8B) where isEVEX: width
        default: isSelectedStore ? width : nil
        }
    }

    private mutating func store(_ inputs: [`Object Code`.Location], _ place: `Object Code`.Address, width: Int, isPartial: Bool) {
        effects.append(.mix(.scratch, inputs))
        guard isPartial, width >= 8 else {
            effects.append(.store([`Object Code`.Location](repeating: .scratch, count: max(1, width / 8)), place, width: width))
            return
        }
        for offset in stride(from: 0, to: width, by: 4) {
            var part = place
            part.displacement &+= Int64(offset)
            effects.append(.store([.scratch], part, width: 4))
        }
    }

    private mutating func storeSelected() {
        let place = segmented(`Object Code`.Address(base: .general(7)))
        store(lanes.all + operandLanes.all, place, width: prefixes.contains(0x66) ? 16 : 8, isPartial: true)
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
        if isStringComparison { return compareStrings() }
        if isMaskOperation { return masks() }
        if isIndexedByVector, let place { return indexed(place) }
        if instruction.map == .escape0F, opcode == 0xF7 { return storeSelected() }
        if instruction.map == .escape0F38, (0xE0...0xEF).contains(opcode), let place { return add(to: place) }
        if insertGeneral() || extractGeneral() { return }
        if let written, let place {
            let inputs = lanes.all + (isSelectedStore ? vectorLanes.all : held)
            store(inputs, place, width: written, isPartial: isSelectedStore || mask != 0)
            return
        }
        packedWide()
    }

    private mutating func packedWide() {
        let isFirst = instruction.map == .escape0F
        let isCompared = isFirst && (0x74...0x76).contains(opcode)
        if place == nil, mask == 0, vectorLanes == operandLanes, isCompared || isFirst && [0x57, 0xEF].contains(opcode) {
            let into = writesMask ? [.mask(selector)] : lanes.all
            for location in into { effects.append(.mix(location, [])) }
            return
        }
        let value = readsMask ? [.mask(Int(modRM & 7))] : readWide().all
        if isFirst, (0x71...0x73).contains(opcode) {
            spread(value + held + (mask == 0 ? [] : vectorLanes.all), into: vectorLanes)
        } else if writesMask {
            effects.append(.mix(.scratch, value + vectorLanes.all + held))
            effects.append(.mix(.mask(selector), [.scratch]))
            if instruction.map == .escape0F38, opcode == 0x68 { effects.append(.mix(.mask(selector ^ 1), [.scratch])) }
            return
        } else {
            var inputs = value + vectorLanes.all + lanes.all + held
            let isBlend = !isEVEX && instruction.map == .escape0F3A && (0x4A...0x4C).contains(opcode)
            if isBlend { inputs += `Object Code`.Location.Lanes(register: Int(immediate >> 4 & 15)).all }
            if isFirst || instruction.map == .evex5, opcode == 0x5E || opcode == 0x51 { effects.append(.time(inputs)) }
            spread(inputs, into: written == nil ? lanes : operandLanes)
        }
        effects.append(.mix(.flags, [.flags, .scratch]))
    }

    private mutating func readWide() -> `Object Code`.Location.Lanes {
        guard let place else { return operandLanes }
        let isScalar =
            instruction.map != .escape0F38 && implied >= 2 && [0x10, 0x51, 0x58, 0x59, 0x5A, 0x5C, 0x5D, 0x5E, 0x5F, 0x7E].contains(opcode)
        effects += `Object Code`.Decoder.gathered(from: place, width: isScalar ? 8 : width)
        return `Object Code`.Location.Lanes(low: .scratch, high: .scratch)
    }
}

extension `Object Code`.Decoder.AMD64 {
    private mutating func masks() {
        let into = `Object Code`.Location.mask(selector)
        let right = `Object Code`.Location.mask(Int(modRM & 7))
        let width = isWide ? (implied == 0 ? 8 : 4) : (implied == 0 ? 2 : 1)
        switch opcode {
        case 0x90:
            effects.append(place.map { .load([into], $0, width: width) } ?? .move(into, right))

        case 0x91: if let place { effects.append(.store([into], place, width: width)) }
        case 0x92: effects.append(.mix(into, [operand()]))
        case 0x93: effects.append(.mix(register(), [right]))
        case 0x98, 0x99: effects.append(.mix(.flags, [into, right]))
        case 0x44, 0x30...0x33: effects.append(.mix(into, [right]))
        case 0x46 where right == .mask(vector), 0x47 where right == .mask(vector): effects.append(.mix(into, []))
        default: effects.append(.mix(into, [.mask(vector), right]))
        }
    }

    private mutating func indexed(_ place: `Object Code`.Address) {
        switch opcode {
        case 0x90...0x93:
            effects.append(.load([.other], place, width: 4))
            spread(lanes.all + elements + [.other], into: lanes)

        case 0xA0...0xA3: store(lanes.all + held, place, width: 4, isPartial: false)
        default: return effects.append(.load([.other], place, width: 4))
        }
        for location in elements { effects.append(.constant(location, 0)) }
    }

    private mutating func add(to place: `Object Code`.Address) {
        let width = isWide ? 8 : 4
        effects.append(.load([.other], place, width: width))
        effects.append(.mix(.flags, [.other, register()]))
        effects.append(.mix(.left, [.other, .general(vector)]))
        effects.append(.choose(.right, [.left, .other], by: [.flags]))
        effects.append(.store([.right], place, width: width))
        put(.other, into: register(), width: width)
    }

    private mutating func insertGeneral() -> Bool {
        let whole = isWide ? 8 : 4
        switch (instruction.map, implied, opcode) {
        case (.escape0F, 1, 0x6E), (.evex5, 1, 0x6E):
            let value = read(width: instruction.map == .evex5 ? 2 : whole)
            effects.append(isWide ? .move(lanes.low, value) : .mix(lanes.low, [value]))
            effects.append(.constant(lanes.high, 0))

        case (.escape0F, 2...3, 0x2A), (.escape0F, 2...3, 0x7B), (.evex5, 2, 0x2A), (.evex5, 2, 0x7B):
            let value = read(width: whole)
            effects.append(.mix(lanes.low, [vectorLanes.low, value]))
            effects.append(.mix(lanes.high, [vectorLanes.high]))

        case (.escape0F, 1, 0xC4), (.escape0F3A, 1, 0x20), (.escape0F3A, 1, 0x22):
            let value = read(width: opcode == 0xC4 ? 2 : opcode == 0x20 ? 1 : whole)
            effects.append(.mix(lanes.low, [vectorLanes.low, value]))
            effects.append(.mix(lanes.high, [vectorLanes.high, value]))

        case (.escape0F38, 1, 0x7A...0x7C) where isEVEX:
            for lane in lanes.all { effects.append(.mix(lane, held + [operand()] + (mask == 0 ? [] : [lane]))) }

        default: return false
        }
        return true
    }

    private mutating func extractGeneral() -> Bool {
        let whole = isWide ? 8 : 4
        switch (instruction.map, implied, opcode) {
        case (.escape0F, 2...3, 0x2C...0x2D), (.escape0F, 2...3, 0x78...0x79), (.evex5, 2, 0x2C...0x2D), (.evex5, 2, 0x78...0x79):
            let value = readLanes(width: instruction.map == .evex5 ? 2 : implied == 2 ? 4 : 8)
            effects.append(.mix(register(), [value.low]))

        case (.escape0F, _, 0x50), (.escape0F, _, 0xC5), (.escape0F, _, 0xD7): effects.append(.mix(register(), operandLanes.all))
        case (.escape0F, 0...1, 0x7E): write(lanes.low, width: whole)

        case (.evex5, 1, 0x7E), (.escape0F3A, 1, 0x14...0x17):
            let width = instruction.map == .evex5 || opcode == 0x15 ? 2 : opcode == 0x14 ? 1 : opcode == 0x16 ? whole : 4
            effects.append(.mix(.other, lanes.all))
            write(.other, width: place == nil ? 8 : width)

        default: return false
        }
        return true
    }
}
