extension Object.Code {
    /// A call instruction in a function: a `bl` or a tail call `b` to a named target, or a branch through a register.
    public struct Call: Sendable, Hashable {
        public let target: Target
        /// The instruction's address in its object file.
        public let address: UInt64
        /// The source line of the call. Where the compiler gave the call no line, the last line before it in the same
        /// function; nil when there is none.
        public let line: Line?

        public init(target: Target, address: UInt64, line: Line?) {
            self.target = target
            self.address = address
            self.line = line
        }
    }
}
