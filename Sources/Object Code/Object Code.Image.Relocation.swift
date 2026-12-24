extension `Object Code`.Image {
    internal struct Relocation: Hashable {
        let target: `Object Code`.Target
        let isIndirect: Bool
    }
}
