extension Object.Code.Hop {
    public enum Verdict: Sendable, Hashable {
        /// The function can change executor, through these of its calls.
        case switches([Object.Code.Call])
        /// The function changes no executor, but can start a task, through these of its calls.
        case spawns([Object.Code.Call])
        /// No call of the function is known to hop or spawn, but one reaches code the graph cannot see.
        case unknown
        /// No hop or spawn is found in the function or anything it calls.
        case clean
    }
}
