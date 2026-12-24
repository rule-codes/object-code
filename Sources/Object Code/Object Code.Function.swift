import Product_Macro

extension `Object Code` {
    @Memberwise
    @frozen public struct Function: Sendable, Hashable {
        public let name: String
        public let object: String
        public let isExternal: Bool
        public let calls: [Call]
        @Default([]) public let references: [Reference]
    }
}
