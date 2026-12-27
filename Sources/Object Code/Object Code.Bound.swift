extension `Object Code` {
    internal enum Bound {}
}

extension `Object Code`.Bound {
    static let largest: Int64 = 1 << 16
    static let most: Int64 = 1 << 22

    static func grown(_ held: Int64?, _ other: Int64?, limits: [Int64] = []) -> Int64? {
        guard let held, let other else { return nil }
        guard other > held else { return held }
        guard other <= largest else { return nil }
        let power = Int64(1) << Int64(64 &- (other &- 1).leadingZeroBitCount)
        return min(limits.first { $0 >= other } ?? power, power)
    }

    static func sum(_ left: Int64?, _ right: Int64?) -> Int64? {
        guard let left, let right else { return nil }
        let span = (left &- 1) &+ (right &- 1)
        return span < `Object Code`.Place.end ? span &+ 1 : nil
    }

    static func moved(_ bound: Int64?, by distance: Int64) -> Int64? {
        guard let bound else { return nil }
        let moved = bound &+ min(max(distance, 0), largest)
        return moved <= largest ? moved : nil
    }

    static func scaled(_ bound: Int64?, by factor: Int64) -> Int64? {
        guard let bound, factor.magnitude <= largest.magnitude else { return nil }
        let span = min(bound &- 1, most) &* factor
        return span < most ? span &+ 1 : nil
    }
}
