extension Object.Code.Unit {
    /// Where a call site goes, before calls between objects resolve.
    enum Site {
        /// A symbol of the object's symbol table, by index.
        case symbol(Int)
        /// An address in the object's `__text`.
        case address(UInt64)
        case indirect
    }
}
