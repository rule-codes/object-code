extension `Object Code`.Image {
    internal struct Section {
        let start: UInt64
        let end: UInt64
        let bytes: [UInt8]
        let isCode: Bool
        let isConstant: Bool
    }
}
