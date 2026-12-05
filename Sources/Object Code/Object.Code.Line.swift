extension Object.Code {
    /// A place in a source file.
    public struct Line: Sendable, Hashable {
        /// The file's path as the line table gives it: its directory and its name.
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
