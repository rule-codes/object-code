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
        return `Object Code`.Instruction(address: address, next: address &+ 4, effects: decoder.effects, control: decoder.control)
    }

    private func bits(_ low: UInt32, _ count: UInt32) -> Int { Int(word >> low & (1 << count &- 1)) }

    private func signed(_ low: UInt32, _ count: UInt32) -> Int64 {
        Int64(Int32(bitPattern: word << (32 &- low &- count)) >> (32 &- count))
    }

    private func number(_ low: UInt32) -> Int { Int(word >> low & 31) }

    private func register(_ index: Int) -> `Object Code`.Location { index == 31 ? .zero : .general(index) }

    private func general(_ low: UInt32) -> `Object Code`.Location { register(number(low)) }

    private func pointer(_ low: UInt32) -> `Object Code`.Location { .general(number(low)) }

    private func lanes(_ low: UInt32) -> `Object Code`.Location.Lanes { `Object Code`.Location.Lanes(register: number(low)) }

    private var isWide: Bool { bits(31, 1) == 1 }

    private var target: `Object Code`.Target? { relocation.map({ $0.target }) }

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

        case 0b011 where bits(22, 1) == 0:
            let distance = Int64(bits(16, 6)) << 4
            effects.append(.offset(pointer(0), pointer(5), bits(30, 1) == 1 ? 0 &- distance : distance))

        case 0b011: effects.append(.mix(general(0), [general(5)]))

        case 0b010:
            let value = Int64(bits(10, 12)) << (bits(22, 1) == 1 ? 12 : 0)
            let isSubtraction = bits(30, 1) == 1
            let distance = isSubtraction ? 0 &- value : value
            let setsFlags = bits(29, 1) == 1
            if setsFlags { effects.append(.mix(.flags, [pointer(5)])) }
            let into = setsFlags ? general(0) : pointer(0)
            if let target {
                effects.append(.address(into, `Object Code`.Address(target: target)))
            } else if isWide {
                effects.append(.offset(into, pointer(5), distance))
            } else {
                effects.append(.offset(.scratch, pointer(5), distance))
                effects.append(.narrow(into, .scratch))
            }
            if setsFlags, isSubtraction, into == .zero { effects.append(.compare(pointer(5), value)) }
            if setsFlags, isWide, into != .zero { effects.append(.test(into)) }

        case 0b100:
            let isTest = bits(29, 2) == 3
            if isTest { effects.append(.mix(.flags, [general(5)])) }
            let into = isTest ? general(0) : pointer(0)
            if bits(29, 2) == 2, let mask, mask > 0, mask & (mask &+ 1) == 0 {
                effects.append(.flip(into, general(5), mask))
            } else {
                let isCommon = bits(29, 2) == 0 || isTest
                effects.append(
                    !isWide || bits(29, 2) == 2
                        ? .mix(into, [general(5)])
                        : isCommon
                            ? .common(into, [general(5)], mask: kept.map(Int64.init(bitPattern:)) ?? -1) : .set(into, general(5), bits: mask ?? 0)
                )
            }
            if bits(29, 2) == 0 || isTest, let mask, mask < `Object Code`.Bound.largest { effects.append(.bound(into, mask + 1)) }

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

    private var mask: Int64? { kept.flatMap(Int64.init(exactly:)) }

    private var kept: UInt64? {
        let (rotation, last, size) = (bits(16, 6), bits(10, 6), isWide ? 64 : 32)
        guard bits(22, 1) == bits(31, 1), rotation < size, last < size - 1 else { return nil }
        let ones = UInt64(1) << (last + 1) &- 1
        let turned = rotation == 0 ? ones : ones >> rotation | ones << (size - rotation)
        return isWide ? turned : turned & 0xFFFF_FFFF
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
            let isShrink = last == size - 1 || (bits(29, 2) == 2 && last >= rotation)
            effects.append(isShrink ? .shrink(general(0), general(5), by: Int64(rotation)) : .mix(general(0), [general(5)]))
            if bits(29, 2) == 2, last >= rotation, last - rotation < 16 { effects.append(.bound(general(0), 1 << Int64(last - rotation + 1))) }
        }
    }

    private mutating func branch() {
        switch (bits(29, 3), bits(24, 5)) {
        case (0b000, _) where bits(26, 3) == 0b101: control = .jump(destination(signed(0, 26) << 2))
        case (0b100, _) where bits(26, 3) == 0b101: control = .call(destination(signed(0, 26) << 2))

        case (0b001, 0b10100), (0b101, 0b10100), (0b001, 0b10101), (0b101, 0b10101):
            if isWide { effects.append(.test(general(0))) }
            control = .branch(destination(signed(5, 19) << 2), on: [general(0)], when: isWide ? bits(24, 1) == 0 ? .equal : .different : nil)

        case (0b001, 0b10110), (0b101, 0b10110), (0b001, 0b10111), (0b101, 0b10111):
            control = .branch(destination(signed(5, 14) << 2), on: [general(0)])

        case (0b010, 0b10100): control = .branch(destination(signed(5, 19) << 2), on: [.flags], when: `Object Code`.Condition(aarch64: bits(0, 4)))

        case (0b110, 0b10110), (0b110, 0b10111):
            switch bits(21, 2) {
            case 0b00: control = .jumpValue(general(5))
            case 0b01: control = .callValue(general(5))
            default: control = .end
            }

        case (0b110, 0b10100):
            if bits(21, 3) == 1 || bits(21, 3) == 2 { control = .trap }

        case (0b110, 0b10101):
            if bits(20, 2) == 3 { effects.append(.mix(general(0), [.flags])) }
            if bits(20, 2) == 1 { effects.append(.mix(.flags, [.flags, general(0)])) }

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
            } else if operation == 1, bits(5, 5) == 31, bits(10, 6) == 0, bits(22, 2) == 0, isWide {
                effects.append(.invert(general(0), general(16)))
            } else if operation == 2, bits(21, 1) == 0, inputs[0] == inputs[1], bits(10, 6) == 0 {
                effects.append(.constant(general(0), 0))
            } else if isWide, operation == 0 || operation == 3, bits(21, 1) == 0, bits(10, 6) == 0 {
                effects.append(.common(general(0), inputs, mask: -1))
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
                let amount = isExtended ? bits(10, 3) : bits(10, 6)
                let isScaled = amount != 0
                let isLeft = isExtended || bits(22, 2) == 0
                let factor = Int64(1) << Int64(amount)
                let given = isExtended ? extended(16) : general(16)
                if isScaled { effects.append(isLeft ? .scale(.scratch, given, factor) : .shrink(.scratch, given, by: Int64(amount))) }
                let right = isScaled ? `Object Code`.Location.scratch : given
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
            let condition = `Object Code`.Condition(aarch64: bits(12, 4))
            if isPlain, let condition {
                effects.append(.select(general(0), inputs[0], or: inputs[1], when: condition))
            } else {
                effects.append(isPlain ? .choose(general(0), inputs, by: [.flags]) : .mix(general(0), inputs + [.flags]))
            }

        case (1, 0b1010, 0b110):
            if bits(30, 1) == 1 {
                effects.append(.mix(general(0), [general(5)]))
            } else {
                if bits(10, 6) == 2 || bits(10, 6) == 3 { effects.append(.time(inputs)) }
                effects.append(.mix(general(0), inputs))
            }

        case (1, 0b1011, _):
            guard isWide, bits(21, 3) == 0, bits(15, 1) == 0, general(10) != .zero else {
                effects.append(.mix(general(0), inputs + [general(10)]))
                return
            }
            effects.append(.mix(.scratch, inputs))
            effects.append(.sum(general(0), general(10), .scratch))

        default:
            effects.append(.unknown(inputs + [general(0)]))
        }
    }

    private mutating func extended(_ low: UInt32) -> `Object Code`.Location {
        let option = bits(13, 3)
        guard option & 3 != 3 else { return general(low) }
        effects.append(.extend(.scratch, general(low), width: 1 << (option & 3), isSigned: option & 4 != 0))
        return .scratch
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
            effects.append(.mix(into.low, [left.low, right.low, lanes(10).low]))
            effects.append(.mix(into.high, []))
            return
        }
        if bits(21, 8) == 0b0111_0000, bits(15, 1) == 0, bits(10, 1) == 1 {
            switch (bits(29, 1), bits(11, 4)) {
            case (0, 0b0001):
                effects.append(.mix(into.low, [general(5)]))
                effects.append(.mix(into.high, [general(5)]))

            case (0, 0b0011):
                if bits(16, 4) == 8 {
                    effects.append(.move(into.lane(isHigh: bits(20, 1) == 1), general(5)))
                } else {
                    for lane in into.all { effects.append(.mix(lane, [lane, general(5)])) }
                }

            case (0, 0b0101), (0, 0b0111):
                if bits(16, 4) == 8 {
                    effects.append(.move(general(0), left.lane(isHigh: bits(20, 1) == 1)))
                } else {
                    effects.append(.mix(general(0), left.all))
                }

            case (1, _) where bits(16, 4) == 8:
                effects.append(.move(into.lane(isHigh: bits(20, 1) == 1), left.lane(isHigh: bits(14, 1) == 1)))

            case (1, _):
                for lane in into.all { effects.append(.mix(lane, [lane] + left.all)) }

            default:
                for lane in into.all { effects.append(.mix(lane, left.all)) }
            }
            return
        }
        if bits(19, 10) == 0b01_1110_0000, bits(10, 1) == 1 {
            let keeps = bits(12, 4) & 0b1001 == 0b0001 || bits(12, 4) & 0b1101 == 0b1001
            for lane in into.all { effects.append(.mix(lane, keeps ? [lane] : [])) }
            return
        }
        if bits(24, 5) == 0b01110, bits(21, 1) == 1, bits(10, 6) == 0b000111 {
            if bits(29, 1) == 0, bits(22, 2) == 2, bits(5, 5) == bits(16, 5) {
                effects.append(.move(into.low, left.low))
                effects.append(bits(30, 1) == 1 ? .move(into.high, left.high) : .constant(into.high, 0))
                return
            }
            if bits(29, 1) == 1, bits(22, 2) == 0, bits(5, 5) == bits(16, 5) {
                for lane in into.all { effects.append(.constant(lane, 0)) }
                return
            }
        }
        let isDivision = bits(24, 5) == 0b01110 && bits(29, 1) == 1 && bits(21, 1) == 1 && bits(10, 6) == 0b111111
        if isDivision { effects.append(.time(left.all + right.all)) }
        let pairs = bits(29, 1) == 1 ? [0b10100, 0b10101, 0b11000, 0b11010, 0b11110] : [0b10100, 0b10101, 0b10111]
        let isLanewise = bits(24, 5) == 0b01110 && bits(21, 1) == 1 && bits(10, 1) == 1 && !pairs.contains(bits(11, 5))
        if isLanewise {
            effects.append(.mix(into.low, [into.low, left.low, right.low]))
            effects.append(.mix(into.high, [into.high, left.high, right.high]))
        } else {
            effects.append(.mix(.scratch, into.all + left.all + right.all))
            for lane in into.all { effects.append(.mix(lane, [.scratch])) }
        }
    }

    private mutating func scalar() {
        let into = lanes(0)
        let left = lanes(5).low
        let right = lanes(16).low
        func finish(_ inputs: [`Object Code`.Location]) {
            effects.append(.mix(into.low, inputs))
            effects.append(.constant(into.high, 0))
        }
        guard bits(21, 1) == 1 else {
            if bits(19, 2) == 3 { effects.append(.mix(general(0), [left])) } else { finish([general(5)]) }
            return
        }
        if bits(10, 6) == 0 {
            switch bits(16, 3) {
            case 0b110 where bits(19, 2) == 0:
                effects.append(isWide ? .move(general(0), left) : .mix(general(0), [left]))

            case 0b111 where bits(19, 2) == 0:
                effects.append(isWide ? .move(into.low, general(5)) : .mix(into.low, [general(5)]))
                effects.append(.constant(into.high, 0))

            case 0b110: effects.append(.move(general(0), lanes(5).high))
            case 0b111: effects.append(.move(into.high, general(5)))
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
    private func held(_ low: UInt32, isVector: Bool, width: Int) -> [`Object Code`.Location] {
        isVector ? (width == 16 ? lanes(low).all : [lanes(low).low]) : [general(low)]
    }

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
            let place = `Object Code`.Address(target: destination(signed(5, 19) << 2))
            let width = isVector ? 4 << bits(30, 2) : (bits(30, 2) == 1 ? 8 : 4)
            access(held(0, isVector: isVector, width: width), place, width: width, isLoad: true)
            if isVector, width < 16 { effects.append(.constant(lanes(0).high, 0)) }

        case 0b111: single(isVector: isVector)
        case 0b001 where isVector: structure()
        case 0b011 where bits(30, 2) == 0 && bits(21, 1) == 0 && bits(10, 2) == 1: bulk()
        default: exclusive()
        }
    }

    private mutating func pair(isVector: Bool) {
        let isTagged = !isVector && bits(30, 2) == 1 && bits(22, 1) == 0
        let scale = isVector ? 2 + bits(30, 2) : (bits(30, 2) == 2 || isTagged ? 3 : 2)
        let size = 1 << scale
        let shift = signed(15, 7) << (isTagged ? 4 : scale)
        let mode = bits(23, 2)
        let base = pointer(5)
        if mode == 3 { effects.append(.offset(base, base, shift)) }
        let start: Int64 = mode == 1 || mode == 3 ? 0 : shift
        let isLoad = bits(22, 1) == 1
        if isLoad { effects.append(.move(.scratch, base)) }
        for (field, displacement) in [(UInt32(0), start), (10, start &+ 1 << scale)] {
            let place = `Object Code`.Address(base: isLoad ? .scratch : base, displacement: displacement)
            access(held(field, isVector: isVector, width: size), place, width: size, isLoad: isLoad)
            if isVector, isLoad, size < 16 { effects.append(.constant(lanes(field).high, 0)) }
        }
        if mode == 1 { effects.append(.offset(base, base, shift)) }
    }

    private mutating func single(isVector: Bool) {
        let isQuad = isVector && bits(30, 2) == 0 && bits(23, 1) == 1
        let scale = isQuad ? 4 : bits(30, 2)
        let size = 1 << scale
        let isLoad = isVector ? bits(22, 1) == 1 : bits(22, 2) != 0
        let isAtomic = bits(24, 1) == 0 && bits(21, 1) == 1 && bits(10, 2) == 0
        if !isVector, bits(24, 1) == 0, bits(21, 1) == 1, bits(10, 1) == 1 { return authenticated() }
        if !isVector, !isAtomic, bits(30, 2) == 3, bits(22, 2) == 2 { return }
        let base = pointer(5)
        let locations = held(0, isVector: isVector, width: size)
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
                place.displacement = Int64(bits(10, 12)) << scale
            }
        } else if bits(21, 1) == 0 {
            switch bits(10, 2) {
            case 0b01: after = signed(12, 9)
            case 0b11: effects.append(.offset(base, base, signed(12, 9)))
            default: place.displacement = signed(12, 9)
            }
        } else if bits(10, 2) == 0b10 {
            place.index = extended(16)
            place.scale = bits(12, 1) == 1 ? Int64(size) : 1
        } else if bits(12, 4) != 0b1100 {
            exchange(size: size)
            return
        }
        access(locations, place, width: size, isLoad: isLoad || isAtomic)
        if isVector, isLoad, size < 16 { effects.append(.constant(lanes(0).high, 0)) }
        if let after { effects.append(.offset(base, base, after)) }
    }

    private mutating func authenticated() {
        let base = pointer(5)
        let distance = (signed(22, 1) << 9 | Int64(bits(12, 9))) << 3
        let isWritten = bits(11, 1) == 1
        if isWritten { effects.append(.offset(base, base, distance)) }
        effects.append(.load([general(0)], `Object Code`.Address(base: base, displacement: isWritten ? 0 : distance), width: 8))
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
        let isOrdered = bits(23, 1) == 1
        if bits(24, 8) == 0b1101_1001, bits(21, 1) == 1 {
            tag()
        } else if bits(24, 5) == 0b11001 {
            let shifted = `Object Code`.Address(base: pointer(5), displacement: signed(12, 9))
            access([general(0)], shifted, width: 1 << bits(30, 2), isLoad: bits(22, 2) != 0)
        } else if bits(21, 1) == 1, isOrdered {
            compare([(number(16), number(0))], scale: bits(30, 2))
        } else if bits(21, 1) == 1, bits(31, 1) == 0 {
            compare([(number(16), number(0)), (number(16) | 1, number(0) | 1)], scale: 2 + bits(30, 1))
        } else {
            let isLoad = bits(22, 1) == 1
            let width = 1 << bits(30, 2)
            effects.append(.move(.scratch, pointer(5)))
            access([general(0)], `Object Code`.Address(base: .scratch), width: width, isLoad: isLoad)
            if bits(21, 1) == 1 { access([general(10)], `Object Code`.Address(base: .scratch, displacement: Int64(width)), width: width, isLoad: isLoad) }
            if !isLoad, !isOrdered { effects.append(.mix(general(16), [])) }
        }
    }

    private mutating func tag() {
        let base = pointer(5)
        let distance = signed(12, 9) << 4
        let mode = bits(10, 2)
        if mode == 3 { effects.append(.offset(base, base, distance)) }
        let place = `Object Code`.Address(base: base, displacement: mode == 0 || mode == 2 ? distance : 0)
        let isZeroing = mode != 0 && bits(22, 1) == 1
        let count = isZeroing ? (bits(23, 1) == 1 ? 4 : 2) : 1
        effects.append(.store([`Object Code`.Location](repeating: .zero, count: count), place, width: isZeroing ? count * 8 : 1))
        if mode == 0, bits(22, 2) == 3 { effects.append(.mix(general(0), [])) }
        if mode == 1 { effects.append(.offset(base, base, distance)) }
    }

    private mutating func bulk() {
        let isFill = bits(22, 2) == 3
        let (target, source, count) = (general(0), general(16), general(5))
        effects.append(.time([count]))
        effects.append(.extent(.other, count, 1))
        if isFill {
            effects.append(.mix(.scratch, [source]))
        } else {
            effects.append(.load([.scratch], `Object Code`.Address(base: source, index: .other), width: 8))
        }
        effects.append(.store([.scratch], `Object Code`.Address(base: target, index: .other), width: 8))
        let isLast = bits(isFill ? 14 : 22, 2) == 2
        for register in isFill ? [target] : [target, source] {
            effects.append(isLast ? .sum(register, register, count) : .choose(register, [register], by: [count]))
        }
        guard isLast else { return }
        effects.append(.constant(count, 0))
    }

    private mutating func compare(_ registers: [(expected: Int, given: Int)], scale: Int) {
        let width = 1 << scale
        var place = `Object Code`.Address(base: pointer(5))
        effects += `Object Code`.Decoder.gathered(from: place, width: registers.count << scale)
        effects.append(.mix(.left, [.scratch] + registers.map { register($0.expected) }))
        for (expected, given) in registers {
            effects.append(.load([.right], place, width: width))
            effects.append(.choose(.other, [.right, register(given)], by: [.left]))
            effects.append(.store([.other], place, width: width))
            effects.append(.move(register(expected), .right))
            place.displacement &+= Int64(width)
        }
    }

    private mutating func structure() {
        let isLoad = bits(22, 1) == 1
        let isMultiple = bits(24, 1) == 0
        let base = pointer(5)
        let count: UInt32
        let scale: Int
        if isMultiple {
            switch bits(12, 4) {
            case 0b0111: count = 1
            case 0b1000, 0b1010: count = 2
            case 0b0100, 0b0110: count = 3
            default: count = 4
            }
            scale = bits(30, 1) == 1 ? 4 : 3
        } else {
            count = 1 &+ (word >> 12 & 2 | word >> 21 & 1)
            switch bits(14, 2) {
            case 0b10: scale = bits(10, 1) == 1 ? 3 : 2
            case 0b11: scale = bits(10, 2)
            default: scale = bits(14, 2)
            }
        }
        let width = 1 << scale
        let isSplit = !isMultiple || bits(12, 4) & 0b0010 == 0
        let held = (0..<count).map { `Object Code`.Location.Lanes(register: (number(0) &+ Int($0)) & 31) }
        if isSplit {
            effects +=
                isLoad
                ? `Object Code`.Decoder.gathered(from: `Object Code`.Address(base: base), width: Int(count) << scale)
                : [.mix(.scratch, held.flatMap({ $0.all }))]
        }
        for (position, lanes) in held.enumerated() {
            let place = `Object Code`.Address(base: base, displacement: Int64(position) << scale)
            let given = scale == 4 ? lanes.all : [lanes.low]
            switch (isLoad, isSplit) {
            case (true, true): for lane in lanes.all { effects.append(.mix(lane, isMultiple ? [.scratch] : [lane, .scratch])) }

            case (true, false):
                effects.append(.load(given, place, width: width))
                if scale < 4 { effects.append(.constant(lanes.high, 0)) }

            case (false, true): effects.append(.store(given.map { _ in .scratch }, place, width: width))
            case (false, false): effects.append(.store(given, place, width: width))
            }
        }
        if bits(23, 1) == 1 {
            let index = number(16)
            effects.append(index == 31 ? .offset(base, base, Int64(count) << scale) : .sum(base, base, .general(index)))
        }
    }
}
