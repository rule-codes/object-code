import Standard_Library_Extensions

extension `Object Code`.Hidden {
    @frozen public enum Callee: Sendable, Hashable {
        case source(Source)
        case unknown
        case clean
    }
}

extension `Object Code`.Hidden {
    public static func callee(_ symbol: String) -> Callee {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if name.hasPrefix("$s") {
            if let source = foundation.first(where: { name.hasSuffix($0.suffix) })?.source { return .source(source) }
            let isStandardLibrary = name.hasPrefix("$ss") || (name.hasPrefix("$sS") && !name.hasPrefix("$sSo"))
            guard isStandardLibrary else { return .unknown }
            return name.hasSuffix("Tj") || name.range(of: "XE") != nil ? .unknown : .clean
        }
        if let source = sources[name] { return .source(source) }
        if `Object Code`.Allocation.Table.running.contains(name) { return .unknown }
        return .clean
    }

    public static func isStorage(_ symbol: String) -> Bool {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        return name.hasPrefix("$s") && (name.hasSuffix("vp") || name.hasSuffix("vpZ"))
    }

    public static let sources: [String: Source] = {
        var table: [String: Source] = [:]
        for name in ["swift_task_localValueGet"] { table[name] = .taskLocal }
        for name in ["swift_once", "dispatch_once", "dispatch_once_f", "pthread_once"] { table[name] = .global }
        for name in [
            "clock_gettime", "clock_gettime_nsec_np", "gettimeofday", "time", "mach_absolute_time",
            "mach_approximate_time", "mach_continuous_time", "swift_get_time", "CFAbsoluteTimeGetCurrent",
        ] { table[name] = .clock }
        for name in [
            "swift_stdlib_random", "arc4random", "arc4random_buf", "arc4random_uniform", "getentropy", "getrandom",
            "SecRandomCopyBytes", "CCRandomGenerateBytes",
        ] { table[name] = .random }
        for name in [
            "getenv", "secure_getenv", "setenv", "unsetenv", "_NSGetEnviron", "_NSGetArgv", "_NSGetArgc", "getcwd",
            "chdir", "getpid", "getppid", "getuid", "geteuid", "getgid", "getegid", "getlogin_r", "gethostname",
            "uname", "sysconf", "sysctl", "sysctlbyname",
        ] { table[name] = .environment }
        for name in [
            "open", "openat", "fopen", "opendir", "stat", "lstat", "access", "mkdir", "mkdirat", "unlink", "unlinkat",
            "rmdir", "rename", "renameat", "renamex_np", "symlink", "readlink", "realpath", "realpath$DARWIN_EXTSN",
            "utimensat", "truncate", "glob", "statfs", "mkstemp", "mkdtemp", "dlopen", "dlsym",
        ] { table[name] = .files }
        for name in [
            "socket", "connect", "bind", "listen", "accept", "getaddrinfo", "gethostbyname", "nw_connection_create",
            "nw_listener_create",
        ] { table[name] = .network }
        for name in [
            "posix_spawn", "posix_spawnp", "fork", "vfork", "execve", "execvp", "kill", "waitpid", "wait4", "system",
            "popen",
        ] { table[name] = .processes }
        return table
    }()

    static let foundation: [(suffix: String, source: Source)] = [
        ("4DateVACycfC", .clock), ("4DateV3nowACvgZ", .clock), ("4UUIDVACycfC", .random),
    ]
}
