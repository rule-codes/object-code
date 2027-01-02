extension `Object Code`.Call {
    internal enum Convention {}
}

extension `Object Code`.Call.Convention {
    static let alignment: Int64 = 16

    static func stack(isARM: Bool) -> `Object Code`.Location { .general(isARM ? 31 : 4) }

    static func context(isARM: Bool) -> `Object Code`.Location { .general(isARM ? 22 : 14) }

    static func error(isARM: Bool) -> `Object Code`.Location { .general(isARM ? 21 : 12) }

    static func leading(isARM: Bool) -> (first: `Object Code`.Location, second: `Object Code`.Location, third: `Object Code`.Location) {
        isARM ? (.general(0), .general(1), .general(2)) : (.general(7), .general(6), .general(2))
    }

    static func task(isARM: Bool) -> (body: `Object Code`.Location, captures: `Object Code`.Location, result: `Object Code`.Location) {
        isARM ? (.general(3), .general(4), .general(5)) : (.general(1), .general(8), .general(9))
    }

    static func receiver(isARM: Bool) -> `Object Code`.Location { .general(isARM ? 20 : 13) }

    static func arguments(isARM: Bool) -> [`Object Code`.Location] {
        (isARM ? [0, 1, 2, 3, 4, 5, 6, 7, 8, 20] : [7, 6, 2, 1, 8, 9, 0, 13]).map(`Object Code`.Location.general)
    }

    static func vectors(isARM: Bool) -> [`Object Code`.Location] {
        (0..<8).flatMap { `Object Code`.Location.Lanes(register: $0).all }
    }

    static func passed(isARM: Bool) -> [`Object Code`.Location] { arguments(isARM: isARM) + vectors(isARM: isARM) }

    static func results(isARM: Bool) -> [`Object Code`.Location] {
        (isARM ? [0, 1, 2, 3, 4, 5, 6, 7, 21] : [0, 2, 1, 8, 12]).map(`Object Code`.Location.general) + vectors(isARM: isARM)
    }

    private static let given = Set([true, false].flatMap { arguments(isARM: $0) + [context(isARM: $0), stack(isARM: $0)] })

    static func isNeverGiven(_ location: `Object Code`.Location) -> Bool { location.isGeneral && !given.contains(location) }

    static func clobbered(isARM: Bool) -> [`Object Code`.Location] {
        (isARM ? Array(0...18) : [0, 1, 2, 6, 7, 8, 9, 10, 11]).map(`Object Code`.Location.general)
            + (0..<32).flatMap { `Object Code`.Location.Lanes(register: $0).all }
            + (0..<8).map(`Object Code`.Location.mask)
            + [.flags, .scratch, .other]
    }
}
