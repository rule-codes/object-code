extension `Object Code`.Program.Body.Loop {
    internal enum Limit: Hashable {
        case constant(Int64)
        case held(`Object Code`.Location)
        case zero
    }
}
