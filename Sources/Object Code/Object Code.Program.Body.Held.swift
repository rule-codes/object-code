extension `Object Code`.Program.Body {
    internal enum Held: Hashable {
        case context(Int64)
        case parent(Int64)
        case resume
        case stack(Int64)
        case given(`Object Code`.Location)
        case code(`Object Code`.Target)
        case entry(`Object Code`.Target)
        case landing(`Object Code`.Target)
    }
}

extension `Object Code`.Program.Body.Held {
    func moved(by distance: Int64) -> Self? {
        switch self {
        case .context(let offset): .context(offset &+ distance)
        case .parent(let offset): .parent(offset &+ distance)
        case .stack(let offset): .stack(offset &+ distance)
        case .resume, .given, .code, .entry, .landing: distance == 0 ? self : nil
        }
    }
}
