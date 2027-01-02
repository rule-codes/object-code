extension `Object Code` {
    internal struct Content: Sendable, Hashable {
        var cells: [Int64: Value] = [:]
        var rest: Value?
        private(set) var from: Int64 = 0
        private(set) var isOverEntry = false
    }
}

extension `Object Code`.Content {
    var isSecret: Bool { rest?.isSecret == true || cells.values.contains(where: { $0.isSecret }) }

    mutating func spread(_ value: `Object Code`.Value, from offset: Int64) {
        let start = min(max(offset, `Object Code`.Place.lowest), `Object Code`.Place.end)
        from = rest == nil ? start : min(from, start)
        if start >= 0 || start == `Object Code`.Place.lowest { isOverEntry = true }
        var value = value
        value.isSecret = value.isSecret
        rest = rest?.joined(value) ?? value
    }

    mutating func spread(_ value: `Object Code`.Value, over place: `Object Code`.Place, width: Int, in region: `Object Code`.Region) {
        guard let reach = place.reach, reach <= (region.isAllocation ? 64 : 1024) else { return spread(value, from: place.offset) }
        var narrow = width == 8 ? value : `Object Code`.Value()
        narrow.isSecret = value.isSecret
        for offset in stride(from: place.offset & ~7, to: place.until &+ Int64(width) &- 1, by: 8) where !isSaved(offset, in: region) {
            cells[offset] = (cells[offset] ?? Self.absent(region, offset) ?? .open).joined(narrow)
        }
    }

    mutating func replace(_ held: `Object Code`.Value, by value: `Object Code`.Value, from offset: Int64) {
        var joined = held.joined(value)
        joined.isSecret = value.isSecret
        rest = nil
        spread(joined, from: offset)
    }

    func isSaved(_ offset: Int64, in region: `Object Code`.Region) -> Bool {
        region == .frame && offset < 0 && cells[offset]?.isSavedRegister == true
    }

    func covers(_ offset: Int64, in region: `Object Code`.Region) -> `Object Code`.Value? {
        region == .frame && offset >= 0 && !isOverEntry ? nil : covers(offset)
    }

    func holds(_ offset: Int64) -> Bool { cells[offset] != nil || covers(offset) != nil }

    func covers(_ offset: Int64) -> `Object Code`.Value? { offset >= from ? rest : nil }

    static let most = 64

    func grown(past held: Self) -> Self {
        guard cells.count > max(held.cells.count, Self.most) else { return held.rest == nil ? self : covered }
        var content = self
        for (offset, value) in cells.sorted(by: { $0.key < $1.key }) where held.cells[offset] == nil { content.spread(value, from: offset) }
        return content.covered
    }

    var covered: Self {
        guard let rest else { return self }
        var content = self
        content.cells = cells.filter { offset, value in offset < from || rest.joined(value) != rest }
        return content
    }

    func joined(_ other: Self, in region: `Object Code`.Region) -> Self {
        guard self != other else { return self }
        var content = self
        for (offset, value) in other.cells {
            content.cells[offset] = (cells[offset] ?? Self.absent(region, offset)).map { $0.joined(value) } ?? value
        }
        for (offset, value) in cells where other.cells[offset] == nil {
            if let absent = Self.absent(region, offset) { content.cells[offset] = value.joined(absent) }
        }
        if let rest = other.rest { content.spread(rest, from: other.from) }
        content.isOverEntry = isOverEntry || other.isOverEntry
        return content
    }

    static func absent(_ region: `Object Code`.Region, _ offset: Int64) -> `Object Code`.Value? {
        region.isOwn ? nil : `Object Code`.Value(`Object Code`.Place(region: region.loaded(at: offset), offset: 0, isExact: true))
    }
}
