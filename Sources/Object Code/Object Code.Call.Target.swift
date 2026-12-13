extension `Object Code`.Call {
    @frozen public enum Target: Sendable, Hashable {
        case function(Int)
        case external(String)
        case indirect
    }
}
