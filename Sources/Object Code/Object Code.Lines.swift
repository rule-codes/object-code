internal import DWARF
import Standard_Library_Extensions

extension `Object Code` {
    internal struct Lines {
        let sequences: [(start: UInt64, end: UInt64, rows: [(address: UInt64, line: Line?)])]
    }
}

extension `Object Code`.Lines {
    init(_ programs: [DWARF.Line.Program]) {
        var sequences: [(start: UInt64, end: UInt64, rows: [(address: UInt64, line: `Object Code`.Line?)])] = []
        for program in programs {
            var rows: [(address: UInt64, line: `Object Code`.Line?)] = []
            for row in program.rows {
                if row.isSequenceEnd {
                    if let first = rows.first {
                        sequences.append((first.address, row.address, rows.sorted { $0.address < $1.address }))
                    }
                    rows = []
                } else {
                    rows.append((row.address, Self.line(of: row, in: program)))
                }
            }
        }
        self.sequences = sequences
    }

    func line(at address: UInt64, from start: UInt64) -> `Object Code`.Line? {
        guard let sequence = sequences.first(where: { $0.start <= address && address < $0.end }) else { return nil }
        let before = sequence.rows.prefix(max(0, sequence.rows.index(partitioning: { $0.address > address })))
        if let line = before.last?.line { return line }
        return before.dropLast().reversed().prefix { $0.address >= start }.lazy.compactMap({ $0.line }).first
    }

    private static func line(of row: DWARF.Line.Row, in program: DWARF.Line.Program) -> `Object Code`.Line? {
        guard row.line != 0, let path = program.path(of: row) else { return nil }
        return `Object Code`.Line(file: path, line: row.line, column: row.column)
    }
}
