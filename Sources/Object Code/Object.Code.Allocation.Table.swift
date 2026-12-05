extension Object.Code.Allocation {
    /// The names `callee(_:)` reads, drawn from the calls of the fleet's release builds.
    public enum Table {}
}

extension Object.Code.Allocation.Table {
    /// C library and Swift runtime entry points that allocate on the heap.
    public static let allocating: Set<String> = [
        "malloc", "calloc", "realloc", "reallocf", "valloc", "posix_memalign", "aligned_alloc",
        "malloc_zone_malloc", "malloc_zone_calloc", "malloc_zone_realloc", "malloc_zone_memalign", "malloc_zone_valloc",
        "strdup", "strndup", "asprintf", "vasprintf", "getaddrinfo", "realpath", "realpath$DARWIN_EXTSN", "getcwd",
        "glob", "opendir", "fopen", "fdopen",
        "objc_alloc", "objc_alloc_init", "objc_allocWithZone", "objc_opt_new",
        "_Znwm", "_Znam", "_ZnwmRKSt9nothrow_t", "_ZnamRKSt9nothrow_t",
        "swift_allocObject", "swift_allocBox", "swift_makeBoxUnique", "swift_allocError", "swift_slowAlloc",
        "swift_bufferAllocate", "swift_coroFrameAlloc", "swift_task_alloc",
    ]

    /// Swift runtime entry points that run code the caller hands them: a global's initializer, a key path's
    /// accessors, a task's body, or the conversions of a dynamic cast.
    public static let running: Set<String> = [
        "swift_once", "swift_getAtKeyPath", "swift_setAtWritableKeyPath", "swift_setAtReferenceWritableKeyPath",
        "swift_modifyAtWritableKeyPath", "swift_modifyAtReferenceWritableKeyPath", "swift_task_create",
        "swift_asyncLet_begin", "swift_asyncLet_start", "swift_dynamicCast", "pthread_once", "dispatch_once",
        "dispatch_once_f",
    ]

    /// C library functions that do not allocate.
    public static let clean: Set<String> = [
        "memcpy", "memmove", "memset", "memcmp", "bzero", "__bzero", "memchr", "strlen", "strnlen", "strcmp",
        "strncmp", "strcpy", "strncpy", "strncat", "strchr", "strrchr", "free", "malloc_size", "malloc_usable_size",
        "__stack_chk_fail", "__chkstk_darwin", "__error", "__errno_location", "__divti3", "__udivti3", "__modti3",
        "__umodti3", "__maskrune",
        "os_unfair_lock_lock", "os_unfair_lock_unlock", "os_unfair_lock_trylock", "pthread_mutex_lock",
        "pthread_mutex_unlock", "pthread_mutex_trylock", "pthread_mutex_init", "pthread_mutex_destroy",
        "pthread_mutexattr_init", "pthread_mutexattr_destroy", "pthread_mutexattr_settype", "pthread_cond_init",
        "pthread_cond_destroy", "pthread_cond_wait", "pthread_cond_signal", "pthread_cond_broadcast",
        "pthread_condattr_init", "pthread_condattr_destroy", "pthread_self", "pthread_getspecific",
        "pthread_setspecific", "pthread_key_create", "pthread_key_delete",
        "read", "write", "pread", "pwrite", "close", "open", "fcntl", "kill", "unlink", "rmdir", "rename",
        "renamex_np", "symlink", "utimensat", "clock_gettime", "getpid", "getenv", "sysconf", "arc4random_buf",
        "sigemptyset", "sigaddset", "sigaction", "kevent", "kqueue", "mmap", "munmap", "madvise", "mprotect",
        "readlink", "setsockopt", "closedir", "freeaddrinfo", "globfree", "gai_strerror", "uuid_parse",
        "uuid_unparse_lower", "uuid_unparse_upper", "getlogin_r",
    ]

    /// The functions of the C mathematics library, in `double` and `float`.
    public static let mathematics: Set<String> = {
        let names = [
            "sin", "cos", "tan", "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
            "exp", "exp2", "expm1", "log", "log2", "log10", "log1p", "pow", "sqrt", "cbrt", "hypot", "erf", "erfc",
            "tgamma", "lgamma", "fmod", "remainder", "remquo", "nan", "floor", "ceil", "round", "trunc", "fma",
        ]
        return Set(names + names.map { $0 + "f" })
    }()

    /// Fragments of a standard library symbol that mark an allocation: a buffer it creates, grows or copies.
    public static let allocatingFragments: [String] = [
        "8allocate", "_allocateUninitialized", "_allocateBufferUninitialized", "15reserveCapacity", "6appendyy",
        "6append10contentsOf", "06appendC0", "4growyySiF", "6resize8original", "4copy8original",
        "21_makeMutableAndUnique", "7cString", "11utf8CString", "18_fromUTF8Repairing", "18_uncheckedFromUTF8",
        "14_fromSubstring", "15minimumCapacity", "ToContiguousArray", "17dictionaryLiteral", "_copyToNewBuffer",
        "_createNewBuffer", "_consumeAndCreateNew", "6sorted", "6joined", "7flatMap", "9repeating5countS2S",
        "10reflecting", "9_typeName", "10validating2as", "5radix9uppercase", "SaySayxGqd__c",
        "ContiguousArrayVyAByxGqd__c", "ArraySliceVyAByxGqd__c", "ShyShyxGqd__nc",
        "SSySSxcs25LosslessStringConvertible", "5print_9separator", "15_print_unlocked",
    ]

    /// Fragments of a standard library symbol whose calls go through an existential the caller does not see.
    public static let unknownFragments: [String] = [
        "KeyedEncodingContainer", "KeyedDecodingContainer", "UnkeyedEncodingContainer", "UnkeyedDecodingContainer",
        "SingleValueEncodingContainer", "SingleValueDecodingContainer", "13DecodingError", "13EncodingError",
    ]
}
