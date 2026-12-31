extension `Object Code`.Call {
    @frozen public enum Target: Hashable {
        case function(Int)
        case external(String)
        case indirect
    }
}
