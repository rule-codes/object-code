extension `Object Code`.Graph {
    internal protocol Mark: OptionSet {
        static var unknown: Self { get }

        init(of function: `Object Code`.Function)

        init(calling symbol: String)

        var ofSpawned: Self { get }
    }
}

extension `Object Code`.Graph.Mark {
    init(of function: `Object Code`.Function) { self = [] }

    var ofSpawned: Self { self }
}
