extension Object.Code {
    @frozen public struct Line: Sendable, Hashable {
        public let file: String
        public let line: UInt64
        public let column: UInt64

        public init(file: String, line: UInt64, column: UInt64) {
            self.file = file
            self.line = line
            self.column = column
        }
    }
}
