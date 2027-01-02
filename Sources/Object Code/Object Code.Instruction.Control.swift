extension `Object Code`.Instruction {
    internal enum Control: Hashable {
        case next
        case jump(`Object Code`.Target)
        case branch(`Object Code`.Target, on: [`Object Code`.Location], when: `Object Code`.Condition? = nil)
        case call(`Object Code`.Target)
        case callValue(`Object Code`.Location)
        case jumpValue(`Object Code`.Location)
        case end
        case trap
    }
}

extension `Object Code`.Instruction.Control {
    var target: UInt64? {
        switch self {
        case .jump(.address(let target)), .branch(.address(let target), _, _), .call(.address(let target)): target
        case .next, .jump, .branch, .call, .callValue, .jumpValue, .end, .trap: nil
        }
    }
}
