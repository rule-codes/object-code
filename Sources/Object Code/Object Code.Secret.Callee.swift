extension `Object Code`.Secret {
    internal enum Callee: Hashable {
        case stops
        case harmless
        case metadata
        case first
        case second
        case allocation
        case reallocation
        case copy(countsBytes: Bool)
        case comparison
        case tag
        case spawn
        case unknown
    }
}

extension `Object Code`.Secret.Callee {
    init(_ symbol: String) {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        let isMetadata = name.hasPrefix("$s") && name.hasSuffix("Ma")
        self =
            Self.table[symbol] ?? Self.table[name]
            ?? (isMetadata || Self.lookups.contains { name.hasPrefix($0) }
                ? .metadata : Self.prefixes.contains { name.hasPrefix($0) } ? .harmless : .unknown)
    }

    func reads(isARM: Bool) -> [`Object Code`.Location]? {
        let given = `Object Code`.Call.Convention.leading(isARM: isARM)
        switch self {
        case .stops, .harmless, .metadata, .allocation: return []
        case .first: return [given.first]
        case .second: return [given.second]
        case .reallocation: return [given.first, given.second]
        case .copy, .comparison, .tag: return [given.first, given.second, given.third]

        case .spawn:
            let task = `Object Code`.Call.Convention.task(isARM: isARM)
            return [task.body, task.captures, task.result]

        case .unknown: return nil
        }
    }

    private static let prefixes = [
        "swift_release", "swift_bridgeObjectRelease", "swift_isUniquelyReferenced", "swift_beginAccess", "swift_endAccess",
        "swift_dealloc", "swift_slowDealloc", "swift_setDeallocating", "swift_arrayDestroy", "swift_retain_x",
        "swift_bridgeObjectRetain_x", "objc_release", "objc_retain_x", "swift_once",
        "swift_stdlib_malloc_size", "malloc_size", "malloc_usable_size", "swift_getWitnessTable", "swift_unknownObjectRelease", "swift_errorRelease", "swift_willThrow", "swift_stackDealloc",
    ]

    private static let lookups = [
        "swift_getObjectType", "swift_getTypeByMangledName", "swift_getGenericMetadata", "__swift_instantiate", "_swift_instantiate",
    ]

    private static let table: [String: Self] = {
        var table: [String: Self] = [:]
        for name in [
            "swift_retain", "swift_retain_n", "swift_bridgeObjectRetain", "swift_bridgeObjectRetain_n", "swift_unknownObjectRetain",
            "swift_errorRetain", "objc_retain", "swift_retain_preservemost", "memset", "bzero", "__bzero", "__memset_chk",
            "swift_dynamicCastClass",
        ] { table[name] = .first }
        for name in ["swift_initStackObject", "swift_initStaticObject"] { table[name] = .second }
        for name in [
            "swift_allocObject", "swift_task_alloc", "swift_slowAlloc", "swift_slowAllocTyped", "malloc", "calloc", "swift_allocBox", "swift_allocError",
            "$sSa28_allocateBufferUninitialized15minimumCapacitys016_ContiguousArrayB0VyxGSi_tFZ",
            "$ss15ContiguousArrayV28_allocateBufferUninitialized15minimumCapacitys01_abD0VyxGSi_tFZ",
            "$ss27_allocateUninitializedArrayySayxG_BptBwlF",
        ] { table[name] = .allocation }
        table["realloc"] = .reallocation
        for name in ["swift_asyncLet_begin", "swift_asyncLet_start"] { table[name] = .spawn }
        for name in ["memcpy", "memmove", "__memcpy_chk", "__memmove_chk", "_memcpy_chk", "_memmove_chk"] {
            table[name] = .copy(countsBytes: true)
        }
        for name in [
            "swift_arrayInitWithCopy", "swift_arrayInitWithTakeNoAlias", "swift_arrayInitWithTakeFrontToBack",
            "swift_arrayInitWithTakeBackToFront", "swift_arrayAssignWithCopyNoAlias",
        ] { table[name] = .copy(countsBytes: false) }
        for name in ["swift_storeEnumTagMultiPayload", "swift_getEnumCaseMultiPayload"] { table[name] = .tag }
        for name in ["memcmp", "bcmp", "strcmp", "strncmp", "strlen"] { table[name] = .comparison }
        for name in [
            "abort", "exit", "__stack_chk_fail", "swift_unexpectedError", "swift_abortRetainUnowned",
            "$ss17_assertionFailure__4file4line5flagss5NeverOs12StaticStringV_SSAHSus6UInt32VtF",
            "$ss18_fatalErrorMessage__4file4line5flagss5NeverOs12StaticStringV_A2HSus6UInt32VtF",
        ] { table[name] = .stops }
        for name in [
            "swift_task_switch", "swift_task_dealloc", "swift_task_future_wait", "swift_task_future_wait_throwing", "swift_asyncLet_get",
            "swift_asyncLet_finish", "swift_continuation_init", "swift_continuation_await", "_swift_implicitisolationactor_to_executor_cast",
            "$sScTss5NeverORszABRs_rlE5yieldyyYaFZ",
            "$s15Synchronization12_MutexHandleV6lockeds6UInt32VvgZ", "$s15Synchronization12_MutexHandleV8unlockeds6UInt32VvgZ",
            "$s15Synchronization12_MutexHandleV9_lockSlowyyF", "$s15Synchronization12_MutexHandleV11_unlockSlowyyF",
        ] { table[name] = .harmless }
        for name in ["free", "swift_stdlib_random", "swift_task_isCurrentExecutor", "clock_gettime", "getrandom", "getentropy", "arc4random_buf"] {
            table[name] = .harmless
        }
        return table
    }()
}
