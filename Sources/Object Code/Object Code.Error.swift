public import Apple_Mach_O
public import DWARF
public import TIS_ELF

extension `Object Code` {
    @frozen public enum Error: Swift.Error, Sendable, Hashable {
        case machO(path: String, Apple.MachO.Error)
        case dwarf(path: String, DWARF.Error)
        case elf(path: String, TIS.ELF.Error)
        case machine(path: String, UInt16)
    }
}
