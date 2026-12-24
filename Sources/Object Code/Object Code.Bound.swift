extension `Object Code` {
    internal enum Bound {}
}

extension `Object Code`.Bound {
    static let largest: Int64 = 1 << 16

    static func grown(_ held: Int64?, _ other: Int64?, limits: [Int64] = []) -> Int64? {
        guard let held, let other else { return nil }
        guard other > held else { return held }
        guard other <= largest else { return nil }
        var power: Int64 = 1
        while power < other { power *= 2 }
        return min(limits.first { $0 >= other } ?? power, power)
    }

    static func sum(_ left: Int64?, _ right: Int64?) -> Int64? {
        guard let left, let right else { return nil }
        return left + right - 1
    }

    static func scaled(_ bound: Int64?, by factor: Int64) -> Int64? {
        guard let bound, factor > 0, factor <= largest else { return nil }
        let scaled = (bound - 1) * factor + 1
        return scaled <= largest * 64 ? scaled : nil
    }
}
