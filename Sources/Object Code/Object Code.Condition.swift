extension `Object Code` {
    internal enum Condition: Hashable {
        case below
        case atLeast
        case equal
        case different
        case atMost
        case above
    }
}

extension `Object Code`.Condition {
    var opposite: Self {
        switch self {
        case .below: .atLeast
        case .atLeast: .below
        case .equal: .different
        case .different: .equal
        case .atMost: .above
        case .above: .atMost
        }
    }

    init?(amd64 code: UInt8) {
        switch code & 0xF {
        case 0x2, 0xC: self = .below
        case 0x3, 0xD: self = .atLeast
        case 0x4: self = .equal
        case 0x5: self = .different
        case 0x6, 0xE: self = .atMost
        case 0x7, 0xF: self = .above
        default: return nil
        }
    }

    init?(aarch64 code: Int) {
        switch code & 0xF {
        case 0x3, 0xB: self = .below
        case 0x2, 0xA: self = .atLeast
        case 0x0: self = .equal
        case 0x1: self = .different
        case 0x9, 0xD: self = .atMost
        case 0x8, 0xC: self = .above
        default: return nil
        }
    }

    func least(against limit: Int64) -> Int64? {
        switch self {
        case .atLeast: limit
        case .above: limit < .max ? limit + 1 : nil
        case .below, .atMost, .equal, .different: nil
        }
    }

    func bound(against limit: Int64, isLoop: Bool) -> Int64? {
        switch self {
        case .below: limit
        case .atMost, .equal: limit < .max ? limit + 1 : nil
        case .different: isLoop && limit > 0 ? limit : nil
        case .atLeast, .above: nil
        }
    }
}
