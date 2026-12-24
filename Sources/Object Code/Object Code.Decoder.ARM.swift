extension `Object Code`.Decoder {
    internal struct ARM {
        let word: UInt32
        let address: UInt64
        let relocation: `Object Code`.Image.Relocation?
        var effects: [`Object Code`.Effect] = []
        var control: `Object Code`.Instruction.Control = .next
    }
}

extension `Object Code`.Decoder.ARM {
    static func instruction(_ word: UInt32, at address: UInt64, relocation: `Object Code`.Image.Relocation?) -> `Object Code`.Instruction {
        var decoder = Self(word: word, address: address, relocation: relocation)
        decoder.decode()
        return `Object Code`.Instruction(address: address, length: 4, effects: decoder.effects, control: decoder.control)
    }

    private func bits(_ low: Int, _ count: Int) -> Int { Int(word >> UInt32(low) & (1 << UInt32(count) - 1)) }

    private func signed(_ low: Int, _ count: Int) -> Int64 {
        let value = Int64(bits(low, count))
        return value >= 1 << Int64(count - 1) ? value - 1 << Int64(count) : value
    }

    private func general(_ low: Int) -> `Object Code`.Location {
        let index = bits(low, 5)
        return index == 31 ? .zero : .general(index)
    }

    private func pointer(_ low: Int) -> `Object Code`.Location { .general(bits(low, 5)) }

    private func lanes(_ low: Int) -> [`Object Code`.Location] { [.low(bits(low, 5)), .high(bits(low, 5))] }

    private var isWide: Bool { bits(31, 1) == 1 }

    private var target: `Object Code`.Target? { relocation.map(\.target) }

    private func destination(_ displacement: Int64) -> `Object Code`.Target {
        target ?? .address(address &+ UInt64(bitPattern: displacement))
    }

    private mutating func decode() {
        switch bits(25, 4) {
        case 0b1000, 0b1001: immediate()
        case 0b1010, 0b1011: branch()
        case 0b0100, 0b0110, 0b1100, 0b1110: memory()
        case 0b0101, 0b1101: register()
        case 0b0111, 0b1111: vector()
        case 0b0000: control = .trap
        default: effects.append(.unknown([general(0), general(5), general(16)]))
        }
    }
}

extension `Object Code`.Decoder.ARM {
    private mutating func immediate() {
        switch bits(23, 3) {
        case 0b000, 0b001:
            let page = signed(5, 19) << 2 | Int64(bits(29, 2))
            let here = isWide ? address & ~0xFFF : address
            let named = target ?? .address(here &+ UInt64(bitPattern: isWide ? page << 12 : page))
            effects.append(.address(general(0), `Object Code`.Address(target: named)))

        case 0b010, 0b011:
            let value = Int64(bits(10, 12)) << (bits(22, 1) == 1 ? 12 : 0)
            let isSubtraction = bits(30, 1) == 1
            let setsFlags = bits(29, 1) == 1
            if setsFlags { effects.append(.mix(.flags, [pointer(5)])) }
            let into = setsFlags ? general(0) : pointer(0)
            if let target {
                effects.append(.address(into, `Object Code`.Address(target: target)))
            } else if isWide {
                effects.append(.offset(into, pointer(5), isSubtraction ? -value : value))
            } else {
                effects.append(.offset(.scratch, pointer(5), isSubtraction ? -value : value))
                effects.append(.narrow(into, .scratch))
            }
            if setsFlags, isSubtraction, into == .zero { effects.append(.compare(pointer(5), value)) }

        case 0b100:
            let isTest = bits(29, 2) == 3
            if isTest { effects.append(.mix(.flags, [general(5)])) }
            let into = isTest ? general(0) : pointer(0)
            effects.append(isWide && bits(29, 2) != 2 ? .mask(into, [general(5)]) : .mix(into, [general(5)]))
            let isLowMask = bits(16, 6) == 0 && bits(22, 1) == bits(31, 1) && bits(10, 6) < 16 && (isWide || bits(10, 6) < 32)
            if bits(29, 2) == 0, isLowMask { effects.append(.bound(into, 1 << Int64(bits(10, 6) + 1))) }

        case 0b101:
            let value = Int64(bits(5, 16)) << Int64(16 * bits(21, 2))
            switch bits(29, 2) {
            case 0: effects.append(.constant(general(0), isWide ? ~value : ~value & 0xFFFF_FFFF))
            case 2: effects.append(.constant(general(0), value))
            default: effects.append(.mask(general(0), [general(0)]))
            }

        case 0b110:
            bitfield()

        default:
            effects.append(.mix(general(0), [general(5), general(16)]))
        }
    }

    private mutating func bitfield() {
        let rotation = bits(16, 6)
        let last = bits(10, 6)
        let size = isWide ? 64 : 32
        guard bits(29, 2) != 1 else { return effects.append(.mix(general(0), [general(5), general(0)])) }
        if rotation == last + 1, bits(29, 2) == 2 {
            effects.append(.scale(general(0), general(5), 1 << Int64(size - rotation)))
        } else if rotation == 0, last >= 31 {
            effects.append(.narrow(general(0), general(5)))
        } else {
            effects.append(.mix(general(0), [general(5)]))
            if bits(29, 2) == 2, last >= rotation, last - rotation < 16 { effects.append(.bound(general(0), 1 << Int64(last - rotation + 1))) }
        }
    }

    private mutating func branch() {
        switch (bits(29, 3), bits(24, 5)) {
        case (0b000, _) where bits(26, 3) == 0b101: control = .jump(destination(signed(0, 26) * 4))
        case (0b100, _) where bits(26, 3) == 0b101: control = .call(destination(signed(0, 26) * 4))

        case (0b001, 0b10100), (0b101, 0b10100), (0b001, 0b10101), (0b101, 0b10101):
            control = .branch(destination(signed(5, 19) * 4), on: [general(0)])

        case (0b001, 0b10110), (0b101, 0b10110), (0b001, 0b10111), (0b101, 0b10111):
            control = .branch(destination(signed(5, 14) * 4), on: [general(0)])

        case (0b010, 0b10100): control = .branch(destination(signed(5, 19) * 4), on: [.flags], when: `Object Code`.Condition(aarch64: bits(0, 4)))

        case (0b110, 0b10110), (0b110, 0b10111):
            switch bits(21, 2) {
            case 0b00: control = .jumpValue(general(5))
            case 0b01: control = .callValue(general(5))
            default: control = .end
            }

        case (0b110, 0b10100):
            if bits(21, 3) == 1 || bits(21, 3) == 2 { control = .trap }

        case (0b110, 0b10101):
            if bits(20, 2) == 3 { effects.append(.mix(general(0), [])) }

        default: control = .trap
        }
    }
}

extension `Object Code`.Decoder.ARM {
    private mutating func register() {
        let inputs = [general(5), general(16)]
        switch (bits(28, 1), bits(24, 4), bits(21, 3)) {
        case (0, 0b1010, _):
            let operation = bits(29, 2)
            if operation == 3 { effects.append(.mix(.flags, inputs)) }
            if operation == 1, bits(5, 5) == 31, bits(10, 6) == 0, bits(22, 2) == 0, bits(21, 1) == 0, isWide {
                effects.append(.move(general(0), general(16)))
            } else if operation == 1, bits(5, 5) == 31, bits(10, 6) == 0, bits(21, 1) == 0 {
                effects.append(.narrow(general(0), general(16)))
            } else if operation == 2, bits(21, 1) == 0, inputs[0] == inputs[1], bits(10, 6) == 0 {
                effects.append(.constant(general(0), 0))
            } else {
                effects.append(isWide && operation != 2 ? .mask(general(0), inputs) : .mix(general(0), inputs))
            }

        case (0, 0b1011, _):
            let isExtended = bits(21, 1) == 1
            let left = isExtended ? pointer(5) : general(5)
            let into = isExtended && bits(29, 1) == 0 ? pointer(0) : general(0)
            if bits(29, 1) == 1 { effects.append(.mix(.flags, [left, general(16)])) }
            if !isWide {
                effects.append(.mix(into, [left, general(16)]))
            } else {
                let isScaled = isExtended ? bits(13, 2) != 3 || bits(10, 3) != 0 : bits(10, 6) != 0
                let isLeft = isExtended || bits(22, 2) == 0
                let factor = Int64(1) << Int64(isExtended ? bits(10, 3) : bits(10, 6))
                if isScaled { effects.append(isLeft ? .scale(.scratch, general(16), factor) : .mix(.scratch, [general(16)])) }
                let right = isScaled ? `Object Code`.Location.scratch : general(16)
                effects.append(bits(30, 1) == 1 ? .difference(into, left, right) : .sum(into, left, right))
            }
            if into == .zero, bits(30, 1) == 1, !isExtended, bits(10, 6) == 0 { effects.append(.order(left, general(16))) }

        case (1, 0b1010, 0b000):
            if bits(29, 1) == 1 {
                effects.append(.mix(.scratch, inputs + [.flags]))
                effects.append(.mix(.flags, inputs + [.flags]))
                effects.append(.move(general(0), .scratch))
            } else {
                effects.append(.mix(general(0), inputs + [.flags]))
            }

        case (1, 0b1010, 0b010):
            effects.append(.mix(.flags, bits(11, 1) == 1 ? [general(5), .flags] : inputs + [.flags]))

        case (1, 0b1010, 0b100):
            let isPlain = isWide && bits(30, 1) == 0 && bits(10, 1) == 0
            effects.append(isPlain ? .choose(general(0), inputs, by: [.flags]) : .mix(general(0), inputs + [.flags]))

        case (1, 0b1010, 0b110):
            if bits(30, 1) == 1 {
                effects.append(.mix(general(0), [general(5)]))
            } else {
                if bits(10, 6) == 2 || bits(10, 6) == 3 { effects.append(.time(inputs)) }
                effects.append(.mix(general(0), inputs))
            }

        case (1, 0b1011, _):
            effects.append(.mix(general(0), inputs + [general(10)]))

        default:
            effects.append(.unknown(inputs + [general(0)]))
        }
    }

    private mutating func vector() {
        let into = lanes(0)
        let left = lanes(5)
        let right = lanes(16)
        if bits(24, 5) == 0b11110, bits(30, 1) == 0, bits(21, 1) == 1 || bits(29, 1) == 0 {
            scalar()
            return
        }
        if bits(24, 5) == 0b11111 {
            effects.append(.mix(into[0], [left[0], right[0], lanes(10)[0]]))
            effects.append(.mix(into[1], []))
            return
        }
        if bits(21, 8) == 0b0111_0000, bits(15, 1) == 0, bits(10, 1) == 1 {
            switch (bits(29, 1), bits(11, 4)) {
            case (0, 0b0001):
                effects.append(.mix(into[0], [general(5)]))
                effects.append(.mix(into[1], [general(5)]))

            case (0, 0b0011):
                let lane = into[bits(16, 5) & 0xF == 8 ? bits(20, 1) : 0]
                if bits(16, 4) == 8 {
                    effects.append(.move(lane, general(5)))
                } else {
                    for lane in into { effects.append(.mix(lane, [lane, general(5)])) }
                }

            case (0, 0b0101), (0, 0b0111):
                if bits(16, 4) == 8 {
                    effects.append(.move(general(0), left[bits(20, 1)]))
                } else {
                    effects.append(.mix(general(0), left))
                }

            case (1, _) where bits(16, 4) == 8:
                effects.append(.move(into[bits(20, 1)], left[bits(14, 1)]))

            case (1, _):
                for lane in into { effects.append(.mix(lane, [lane] + left)) }

            default:
                for lane in into { effects.append(.mix(lane, left)) }
            }
            return
        }
        if bits(19, 10) == 0b01_1110_0000, bits(10, 1) == 1 {
            let keeps = bits(12, 4) & 0b1001 == 0b0001 || bits(12, 4) & 0b1101 == 0b1001
            for lane in into { effects.append(.mix(lane, keeps ? [lane] : [])) }
            return
        }
        if bits(24, 5) == 0b01110, bits(21, 1) == 1, bits(10, 6) == 0b000111 {
            if bits(29, 1) == 0, bits(22, 2) == 2, bits(5, 5) == bits(16, 5) {
                effects.append(.move(into[0], left[0]))
                effects.append(bits(30, 1) == 1 ? .move(into[1], left[1]) : .constant(into[1], 0))
                return
            }
            if bits(29, 1) == 1, bits(22, 2) == 0, bits(5, 5) == bits(16, 5) {
                for lane in into { effects.append(.constant(lane, 0)) }
                return
            }
        }
        let isDivision = bits(24, 5) == 0b01110 && bits(29, 1) == 1 && bits(21, 1) == 1 && bits(10, 6) == 0b111111
        if isDivision { effects.append(.time(left + right)) }
        let isLanewise = bits(24, 5) == 0b01110 && bits(21, 1) == 1 && bits(10, 1) == 1 && ![0b10111, 0b10100, 0b10101].contains(bits(11, 5))
        if isLanewise {
            for lane in 0..<2 { effects.append(.mix(into[lane], [into[lane], left[lane], right[lane]])) }
        } else {
            effects.append(.mix(.scratch, into + left + right))
            for lane in into { effects.append(.mix(lane, [.scratch])) }
        }
    }

    private mutating func scalar() {
        let into = lanes(0)
        let left = lanes(5)[0]
        let right = lanes(16)[0]
        func finish(_ inputs: [`Object Code`.Location]) {
            effects.append(.mix(into[0], inputs))
            effects.append(.constant(into[1], 0))
        }
        guard bits(21, 1) == 1 else { return finish([general(5), left]) }
        if bits(10, 6) == 0 {
            switch bits(16, 3) {
            case 0b110 where bits(19, 2) == 0:
                effects.append(isWide ? .move(general(0), left) : .mix(general(0), [left]))

            case 0b111 where bits(19, 2) == 0:
                effects.append(isWide ? .move(into[0], general(5)) : .mix(into[0], [general(5)]))
                effects.append(.constant(into[1], 0))

            case 0b110: effects.append(.move(general(0), lanes(5)[1]))
            case 0b111: effects.append(.move(into[1], general(5)))
            case 0b010, 0b011: finish([general(5)])
            default: effects.append(.mix(general(0), [left]))
            }
            return
        }
        switch bits(10, 2) {
        case 0b10:
            if bits(12, 4) == 1 { effects.append(.time([left, right])) }
            finish([left, right])

        case 0b11: finish([left, right, .flags])
        case 0b01: effects.append(.mix(.flags, [left, right, .flags]))

        default:
            if bits(13, 1) == 1, bits(12, 1) == 0, bits(14, 2) == 0 {
                effects.append(.mix(.flags, [left, right]))
            } else if bits(12, 1) == 1 {
                finish([])
            } else {
                if bits(15, 6) == 3 { effects.append(.time([left])) }
                finish([left])
            }
        }
    }
}

extension `Object Code`.Decoder.ARM {
    private mutating func access(
        _ locations: [`Object Code`.Location],
        _ place: `Object Code`.Address,
        width: Int,
        isLoad: Bool
    ) {
        effects.append(isLoad ? .load(locations, place, width: width) : .store(locations, place, width: width))
    }

    private mutating func memory() {
        let isVector = bits(26, 1) == 1
        switch bits(27, 3) {
        case 0b101: pair(isVector: isVector)

        case 0b011 where bits(24, 1) == 0:
            guard bits(30, 2) != 3 || isVector else { return }
            let place = `Object Code`.Address(target: destination(signed(5, 19) * 4))
            let width = isVector ? 4 << bits(30, 2) : (bits(30, 2) == 1 ? 8 : 4)
            access(isVector ? lanes(0) : [general(0)], place, width: width, isLoad: true)
            if isVector, width < 16 { effects.append(.constant(lanes(0)[1], 0)) }

        case 0b111: single(isVector: isVector)
        case 0b001 where isVector: structure()
        case 0b001, 0b011: exclusive()
        default: effects.append(.unknown([general(0), general(5), general(16)]))
        }
    }

    private mutating func pair(isVector: Bool) {
        let size = isVector ? 4 << bits(30, 2) : (bits(30, 2) == 2 ? 8 : 4)
        let shift = signed(15, 7) * Int64(size)
        let mode = bits(23, 2)
        let base = pointer(5)
        if mode == 3 { effects.append(.offset(base, base, shift)) }
        let start: Int64 = mode == 1 || mode == 3 ? 0 : shift
        let isLoad = bits(22, 1) == 1
        for (position, field) in [0, 10].enumerated() {
            let place = `Object Code`.Address(base: isLoad ? .scratch : base, displacement: start + Int64(position * size))
            if isLoad, position == 0 { effects.append(.move(.scratch, base)) }
            access(isVector ? lanes(field) : [general(field)], place, width: size, isLoad: isLoad)
            if isVector, isLoad, size < 16 { effects.append(.constant(lanes(field)[1], 0)) }
        }
        if mode == 1 { effects.append(.offset(base, base, shift)) }
    }

    private mutating func single(isVector: Bool) {
        let isQuad = isVector && bits(30, 2) == 0 && bits(23, 1) == 1
        let size = isQuad ? 16 : 1 << bits(30, 2)
        let isLoad = isVector ? bits(22, 1) == 1 : bits(22, 2) != 0
        if !isVector, bits(30, 2) == 3, bits(22, 2) == 2 { return }
        let base = pointer(5)
        let locations = isVector ? lanes(0) : [general(0)]
        var place = `Object Code`.Address(base: base)
        var after: Int64?
        if bits(24, 1) == 1 {
            if let relocation {
                if relocation.isIndirect {
                    effects.append(.address(general(0), `Object Code`.Address(target: relocation.target)))
                    return
                }
                place = `Object Code`.Address(target: relocation.target)
            } else {
                place.displacement = Int64(bits(10, 12) * size)
            }
        } else if bits(21, 1) == 0 {
            switch bits(10, 2) {
            case 0b01: after = signed(12, 9)
            case 0b11: effects.append(.offset(base, base, signed(12, 9)))
            default: place.displacement = signed(12, 9)
            }
        } else if bits(10, 2) == 0b10 {
            place.index = general(16)
            place.scale = bits(12, 1) == 1 ? Int64(size) : 1
        } else {
            exchange(size: size)
            return
        }
        access(locations, place, width: size, isLoad: isLoad)
        if isVector, isLoad, size < 16 { effects.append(.constant(lanes(0)[1], 0)) }
        if let after { effects.append(.offset(base, base, after)) }
    }

    private mutating func exchange(size: Int) {
        let place = `Object Code`.Address(base: pointer(5))
        effects.append(.mix(.other, [general(16)]))
        effects.append(.load([.scratch], place, width: size))
        effects.append(.mix(.other, [.other, .scratch]))
        effects.append(.store([.other], place, width: size))
        effects.append(.move(general(0), .scratch))
    }

    private mutating func exclusive() {
        let size = 1 << bits(30, 2)
        let place = `Object Code`.Address(base: pointer(5))
        if bits(24, 5) == 0b11001 {
            let shifted = `Object Code`.Address(base: pointer(5), displacement: signed(12, 9))
            access([general(0)], shifted, width: size, isLoad: bits(22, 2) != 0)
            return
        }
        let isCompare = bits(21, 1) == 1 && (bits(23, 1) == 1 || bits(31, 1) == 0)
        if isCompare {
            effects.append(.move(.other, general(0)))
            effects.append(.load([general(16)], place, width: size))
            effects.append(.store([.other], place, width: size))
            return
        }
        let isLoad = bits(22, 1) == 1
        access([general(0)], place, width: size, isLoad: isLoad)
        if !isLoad, bits(23, 1) == 0 { effects.append(.mix(general(16), [])) }
    }

    private mutating func structure() {
        let isLoad = bits(22, 1) == 1
        let base = pointer(5)
        let count: Int
        let width: Int
        if bits(24, 1) == 0 {
            count = [0b0111: 1, 0b1010: 2, 0b1000: 2, 0b0110: 3, 0b0100: 3][bits(12, 4)] ?? 4
            width = bits(30, 1) == 1 ? 16 : 8
        } else {
            count = 1 + (bits(13, 1) << 1 | bits(21, 1))
            width = 1 << min(bits(14, 2), 3)
        }
        for position in 0..<count {
            let index = (bits(0, 5) + position) % 32
            let place = `Object Code`.Address(base: base, displacement: Int64(position * width))
            let held: [`Object Code`.Location] = [.low(index), .high(index)]
            if isLoad {
                if bits(24, 1) == 1 || bits(12, 4) & 0b0010 == 0 {
                    effects.append(.load([.scratch], `Object Code`.Address(base: base), width: count * width))
                    for lane in held { effects.append(.mix(lane, [lane, .scratch])) }
                } else {
                    effects.append(.load(held, place, width: width))
                }
            } else {
                effects.append(.mix(.scratch, held))
                effects.append(width < 16 ? .store([.scratch], place, width: width) : .store(held, place, width: width))
            }
        }
        if bits(23, 1) == 1 {
            let index = bits(16, 5)
            effects.append(index == 31 ? .offset(base, base, Int64(count * width)) : .sum(base, base, .general(index)))
        }
    }
}
