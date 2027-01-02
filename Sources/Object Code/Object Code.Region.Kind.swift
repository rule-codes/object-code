extension `Object Code`.Region {
    internal indirect enum Kind: Sendable, Hashable {
        case frame
        case entry(`Object Code`.Location)
        case allocation(UInt64, from: UInt64?)
        case earlier(UInt64)
        case section(Int, at: UInt64?)
        case code(Int, at: UInt64?)
        case symbol(String)
        case loaded(`Object Code`.Region, Int64)
    }
}

extension `Object Code`.Region.Kind {
    var depth: Int { if case .loaded(let parent, _) = self { parent.kind.depth &+ 1 } else { 0 } }
}
