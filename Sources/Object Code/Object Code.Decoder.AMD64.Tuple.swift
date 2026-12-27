internal import Intel_SDM

extension `Object Code`.Decoder.AMD64 {
    internal enum Tuple: Hashable {
        case vector
        case half
        case quarter
        case eighth
        case converted
        case doubled
        case element
        case short
        case bytes(Int64)
    }
}

extension `Object Code`.Decoder.AMD64.Tuple {
    init(map: Intel.SDM.Instruction.Map, prefix: UInt8, opcode: UInt8) {
        switch map {
        case .escape0F: self.init(first: prefix, opcode)
        case .escape0F38: self.init(second: prefix, opcode)
        case .escape0F3A: self.init(third: prefix, opcode)
        case .evex5: self.init(fifth: prefix, opcode)
        case .evex6: self.init(sixth: prefix, opcode)
        case .primary: self = .vector
        }
    }

    private init(first prefix: UInt8, _ opcode: UInt8) {
        switch (prefix, opcode) {
        case (0...1, 0x12), (0...1, 0x13), (0...1, 0x16), (0...1, 0x17), (1, 0xD6), (2, 0x7E): self = .bytes(8)
        case (3, 0x12): self = .doubled
        case (0, 0x5A): self = .half
        case (1, 0x78...0x7B), (2, 0x7A), (2, 0xE6): self = .converted
        case (1, 0xC4): self = .bytes(2)
        case (1, 0xD1...0xD3), (1, 0xE1...0xE2), (1, 0xF1...0xF3): self = .bytes(16)
        case (0...1, 0x2E...0x2F), (1, 0x6E), (1, 0x7E): self = .element
        case (2, 0x2C...0x2D), (2, 0x78...0x79): self = .bytes(4)
        case (3, 0x2C...0x2D), (3, 0x78...0x79): self = .bytes(8)
        case (2...3, 0x10...0x11), (2...3, 0x2A), (2...3, 0x51), (2...3, 0x58...0x5A), (2...3, 0x5C...0x5F), (2...3, 0x7B), (2...3, 0xC2): self = .element
        default: self = .vector
        }
    }

    private init(second prefix: UInt8, _ opcode: UInt8) {
        switch (prefix, opcode) {
        case (_, 0xE0...0xF7): self = .bytes(1)
        case (1, 0x13): self = .half
        case (1, 0x18), (1, 0x58): self = .bytes(4)
        case (1, 0x19), (1, 0x59): self = .bytes(8)
        case (1, 0x1A), (1, 0x5A), (3, 0x52...0x53), (3, 0x9A...0x9B), (3, 0xAA...0xAB): self = .bytes(16)
        case (1, 0x1B), (1, 0x5B): self = .bytes(32)
        case (1, 0x78): self = .bytes(1)
        case (1, 0x79): self = .bytes(2)
        case (1, 0x62...0x63): self = .short

        case (1, 0x20...0x25), (1, 0x30...0x35), (2, 0x10...0x15), (2, 0x20...0x25), (2, 0x30...0x35):
            switch opcode & 0xF {
            case 1, 4: self = .quarter
            case 2: self = .eighth
            default: self = .half
            }

        case (1, 0x88...0x8B), (1, 0x90...0x93), (1, 0xA0...0xA3), (1, 0xC6...0xC7), (1, 0x2D), (1, 0x43), (1, 0x4D), (1, 0x4F), (1, 0xCB), (1, 0xCD): self = .element
        case (1, 0x99...0x9F), (1, 0xA9...0xAF), (1, 0xB9...0xBF): self = opcode & 1 == 1 ? .element : .vector
        default: self = .vector
        }
    }

    private init(third prefix: UInt8, _ opcode: UInt8) {
        switch opcode {
        case 0x0A, 0x0B, 0x27, 0x51, 0x55, 0x57, 0x67: self = .element
        case 0x14, 0x20, 0xF0: self = .bytes(1)
        case 0x15: self = .bytes(2)
        case 0x16, 0x22: self = .element
        case 0x17, 0x21: self = .bytes(4)
        case 0x18, 0x19, 0x38, 0x39: self = .bytes(16)
        case 0x1A, 0x1B, 0x3A, 0x3B: self = .bytes(32)
        case 0x1D: self = .half
        case 0xC2: self = prefix == 2 ? .element : .vector
        default: self = .vector
        }
    }

    private init(fifth prefix: UInt8, _ opcode: UInt8) {
        switch (prefix, opcode) {
        case (0, 0x5A), (1, 0x78...0x7B): self = .quarter
        case (0, 0x78...0x79), (1...2, 0x5B): self = .half
        case (0, 0x1D), (0, 0x2E...0x2F), (1, 0x6E), (1, 0x7E), (3, 0x5A): self = .element
        case (2, 0x10...0x11), (2, 0x2A), (2, 0x2C...0x2D), (2, 0x51), (2, 0x58...0x5A), (2, 0x5C...0x5F), (2, 0x78...0x79), (2, 0x7B): self = .element
        default: self = .vector
        }
    }

    private init(sixth prefix: UInt8, _ opcode: UInt8) {
        switch (prefix, opcode) {
        case (1, 0x13): self = .half
        case (0, 0x13), (1, 0x2D), (1, 0x43), (1, 0x4D), (1, 0x4F), (2...3, 0x57), (2...3, 0xD7): self = .element
        case (1, 0x99...0x9F), (1, 0xA9...0xAF), (1, 0xB9...0xBF): self = opcode & 1 == 1 ? .element : .vector
        default: self = .vector
        }
    }

    static func element(map: Intel.SDM.Instruction.Map, prefix: UInt8, opcode: UInt8, isWide: Bool) -> Int64 {
        let isHalfPrecision =
            switch (map, prefix, opcode) {
            case (.evex5, 0, 0x1D), (.evex5, 0, 0x5B), (.evex5, 1, 0x1D), (.evex5, 1, 0x5A), (.evex5, 2, 0x2A), (.evex5, 2, 0x7B), (.evex5, 3, 0x5A), (.evex5, 3, 0x7A): false
            case (.evex5, _, _), (.evex6, 0...1, _), (.escape0F3A, 0, _), (.escape0F3A, 2, _): true
            default: false
            }
        return isHalfPrecision ? 2 : isWide ? 8 : 4
    }

    func size(vector: Int64, element: Int64, isWide: Bool, isBroadcast: Bool) -> Int64 {
        switch self {
        case .vector where isBroadcast, .half where isBroadcast, .quarter where isBroadcast, .converted where isBroadcast: element
        case .vector: vector
        case .half: vector / 2
        case .quarter: vector / 4
        case .eighth: vector / 8
        case .converted: isWide ? vector : vector / 2
        case .doubled: vector == 16 ? 8 : vector
        case .element: element
        case .short: isWide ? 2 : 1
        case .bytes(let count): count
        }
    }
}
