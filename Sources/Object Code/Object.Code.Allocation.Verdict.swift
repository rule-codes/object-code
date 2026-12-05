extension Object.Code.Allocation {
    public enum Verdict: Sendable, Hashable {
        /// The function can allocate, through these of its calls.
        case allocates([Object.Code.Call])
        /// No call of the function is known to allocate, but one reaches code the graph cannot see.
        case unknown
        /// No allocation call is found in the function or anything it calls.
        case clean
    }
}
