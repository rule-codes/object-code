extension `Object Code` {
    @frozen public struct Line: Sendable, Hashable {
        // swift-linter:disable:next raw concept
        // REASON: the file name is the string a DWARF line table records, written on the machine that compiled the object, not a path on this file system.
        public let file: String
        public let line: UInt64
        public let column: UInt64

        // swift-linter:disable:next raw concept
        // REASON: the file name is the string a DWARF line table records, written on the machine that compiled the object, not a path on this file system.
        public init(file: String, line: UInt64, column: UInt64) {
            self.file = file
            self.line = line
            self.column = column
        }
    }
}
