public import Apple_Mach_O
public import Dwarfstd_Dwarf

extension Object.Code {
    public enum Error: Swift.Error, Sendable, Hashable {
        /// The object file at `path` could not be read as Mach-O.
        case machO(path: String, Apple.MachO.Error)
        /// The line table of the object file at `path` could not be read.
        case dwarf(path: String, Dwarfstd.DWARF.Error)
    }
}
