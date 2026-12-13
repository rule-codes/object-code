public import Apple_Mach_O
public import DWARF

extension `Object Code` {
    @frozen public enum Error: Swift.Error, Sendable, Hashable {
        case machO(path: String, Apple.MachO.Error)
        case dwarf(path: String, DWARF.Error)
    }
}
