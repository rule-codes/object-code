public import Apple_Mach_O
public import Dwarfstd_Dwarf

extension `Object Code` {
    @frozen public enum Error: Swift.Error, Sendable, Hashable {
        case machO(path: String, Apple.MachO.Error)
        case dwarf(path: String, Dwarfstd.DWARF.Error)
    }
}
