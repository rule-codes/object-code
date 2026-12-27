extension `Object Code`.Unit {
    enum Site: Hashable {
        case symbol(name: String, isLocal: Bool)
        case address(UInt64)
        case indirect
    }
}
