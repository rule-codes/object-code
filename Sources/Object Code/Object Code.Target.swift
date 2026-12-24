extension `Object Code` {
    internal enum Target: Hashable {
        case address(UInt64)
        case symbol(String, Int64)
    }
}
