extension Object.Code.Call {
    public enum Target: Sendable, Hashable {
        /// A function of the graph, by its index in `functions`.
        case function(Int)
        /// A symbol no object of the graph defines, such as a runtime or a C library function.
        case external(String)
        /// A branch through a register (`blr`, `br` and their authenticated forms): a closure, a witness or a jump
        /// table, which the object does not name.
        case indirect
    }
}
