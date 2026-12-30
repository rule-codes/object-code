extension `Object Code`.Secret.Finding {
    @frozen public enum Unknown: Sendable, Hashable {
        case call(String)
        case indirect
        case pointer
        case extent
        case instruction
        case depth
        case size
    }
}
