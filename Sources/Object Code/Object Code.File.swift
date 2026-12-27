internal import Apple_Mach_O
internal import TIS_ELF

extension `Object Code` {
    internal enum File {
        case elf(TIS.ELF.File)
        case machO(Apple.MachO.File)
    }
}

extension `Object Code`.File {
    init(object: String, bytes: [UInt8]) throws(`Object Code`.Error) {
        if bytes.starts(with: [0x7F, 0x45, 0x4C, 0x46]) {
            do { self = .elf(try TIS.ELF.File(bytes)) } catch { throw .elf(path: object, error) }
        } else {
            do { self = .machO(try Apple.MachO.File(bytes)) } catch { throw .machO(path: object, error) }
        }
    }
}
