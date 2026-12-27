extension `Object Code` {
    internal enum Decoder {}
}

extension `Object Code`.Decoder {
    static func gathered(from place: `Object Code`.Address, width: Int) -> [`Object Code`.Effect] {
        var effects: [`Object Code`.Effect] = [.constant(.scratch, 0)]
        for offset in stride(from: 0, to: width, by: 8) {
            var word = place
            word.displacement &+= Int64(offset)
            effects.append(.load([.other], word, width: min(width, 8)))
            effects.append(.mix(.scratch, [.scratch, .other]))
        }
        return effects
    }
}
