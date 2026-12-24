public import DWARF

extension `Object Code` {
    @frozen public struct Line: Sendable, Hashable {
        public let file: DWARF.Line.Path
        public let line: UInt64
        public let column: UInt64

        public init(file: DWARF.Line.Path, line: UInt64, column: UInt64) {
            self.file = file
            self.line = line
            self.column = column
        }
    }
}
