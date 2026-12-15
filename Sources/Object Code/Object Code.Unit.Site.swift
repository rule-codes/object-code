extension `Object Code`.Unit {
    enum Site {
        case symbol(name: String, isLocal: Bool)
        case address(UInt64)
        case indirect
    }
}
