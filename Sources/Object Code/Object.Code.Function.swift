extension Object.Code {
    /// A function of an object file: the code from its symbol to the next symbol of its section.
    public struct Function: Sendable, Hashable {
        /// Its symbol, as the object names it (`_$s…` for Swift).
        public let name: String
        /// The label the object was given, such as its path.
        public let object: String
        /// Whether other objects can call it (`N_EXT`).
        public let isExternal: Bool
        public let calls: [Call]

        public init(name: String, object: String, isExternal: Bool, calls: [Call]) {
            self.name = name
            self.object = object
            self.isExternal = isExternal
            self.calls = calls
        }
    }
}
