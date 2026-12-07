internal import Dwarfstd_Dwarf

extension Object.Code {
    /// The line tables of one object file, to look up the source line of an address.
    internal struct Lines {
        /// Each sequence: its first address, the address after it, and its rows sorted by address.
        let sequences: [(start: UInt64, end: UInt64, rows: [(address: UInt64, line: Line?)])]
    }
}

extension Object.Code.Lines {
    init(_ programs: [Dwarfstd.DWARF.Line.Program]) {
        var sequences: [(start: UInt64, end: UInt64, rows: [(address: UInt64, line: Object.Code.Line?)])] = []
        for program in programs {
            var rows: [(address: UInt64, line: Object.Code.Line?)] = []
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

    /// The line of the last row at or before `address` in the sequence that holds it. A row of line 0, code the
    /// compiler made without a line, gives the line of the last row before it at or after `start`.
    func line(at address: UInt64, from start: UInt64) -> Object.Code.Line? {
        guard let sequence = sequences.first(where: { $0.start <= address && address < $0.end }) else { return nil }
        var low = 0
        var high = sequence.rows.count
        while low < high {
            let middle = (low + high) / 2
            if sequence.rows[middle].address <= address { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return nil }
        let holding = sequence.rows[low - 1]
        if let line = holding.line { return line }
        return sequence.rows[..<(low - 1)].reversed().prefix { $0.address >= start }.lazy.compactMap(\.line).first
    }

    private static func line(of row: Dwarfstd.DWARF.Line.Row, in program: Dwarfstd.DWARF.Line.Program) -> Object.Code.Line? {
        guard row.line != 0, row.file < UInt64(program.files.count) else { return nil }
        let file = program.files[Int(row.file)]
        var path = file.name
        if !path.hasPrefix("/"), file.directory < UInt64(program.directories.count) {
            let directory = program.directories[Int(file.directory)]
            if !directory.isEmpty { path = directory + "/" + path }
        }
        return Object.Code.Line(file: path, line: row.line, column: row.column)
    }
}
