extension `Object Code` {
    internal struct Address: Hashable {
        var base: Location?
        var index: Location?
        var scale: Int64 = 1
        var displacement: Int64 = 0
        var target: Target?
    }
}

extension `Object Code`.Address {
    var locations: [`Object Code`.Location] { [base, index].compactMap(\.self) }
}
