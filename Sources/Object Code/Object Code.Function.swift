extension `Object Code` {
    @frozen public struct Function: Sendable, Hashable {
        public let name: String
        public let object: String
        public let isExternal: Bool
        public let calls: [Call]
        public let references: [Reference]

        public init(name: String, object: String, isExternal: Bool, calls: [Call], references: [Reference] = []) {
            self.name = name
            self.object = object
            self.isExternal = isExternal
            self.calls = calls
            self.references = references
        }
    }
}
