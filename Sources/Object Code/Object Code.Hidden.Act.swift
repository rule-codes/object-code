import Standard_Library_Extensions

extension `Object Code`.Hidden {
    // UNFROZEN: What a call out of the graph does; gains a case where a caller has to tell two deeds apart.
    public enum Act: Sendable, Hashable, CaseIterable {
        case taskLocal
        case global
        case sleep
        case clock
        case date
        case random
        case environment
        case files
        case connection
        case listening
        case spawn
        case signal
    }
}

extension `Object Code`.Hidden.Act {
    public var source: `Object Code`.Hidden.Source {
        switch self {
        case .taskLocal: .taskLocal
        case .global: .global
        case .sleep, .clock, .date: .clock
        case .random: .random
        case .environment: .environment
        case .files: .files
        case .connection, .listening: .network
        case .spawn, .signal: .processes
        }
    }
}

extension `Object Code`.Hidden {
    public static func act(_ symbol: String) -> Act? {
        let name = symbol.hasPrefix("_") ? String(symbol.dropFirst()) : symbol
        if let act = named(name) { return act }
        guard name.hasPrefix("$s"), !name.hasSuffix("Tu") else { return nil }
        guard let found = members.first(where: { name.hasPrefix($0.prefix) && ($0.part.isEmpty || name.range(of: $0.part) != nil) })
        else { return nil }
        return found.act == .random && name.range(of: "5using") != nil ? nil : found.act
    }

    static func named(_ name: String) -> Act? {
        if let act = acts[name] { return act }
        guard name.hasPrefix("$s") else { return nil }
        return foundation.first { name.hasSuffix($0.suffix) }?.act
    }

    private static let acts: [String: Act] = {
        var table: [String: Act] = [:]
        for name in [
            "swift_task_localValueGet",
            "$ss9TaskLocalC3getxyF", "$ss9TaskLocalC12wrappedValuexvg",
            "$sScTss5NeverORszABRs_rlE4nameSSSgvgZ", "$sScTss5NeverORszABRs_rlE15currentPriorityScPvgZ",
            "$sScTss5NeverORszABRs_rlE12basePriorityScPSgvgZ", "$sScTss5NeverORszABRs_rlE11isCancelledSbvgZ",
            "$sScTss5NeverORszABRs_rlE17checkCancellationyyKFZ", "$ss21withUnsafeCurrentTask4bodyxxSctSgKXE_tKlF",
            "$ss21withUnsafeCurrentTask4bodyxxSctSgYaKXE_tYaKlF",
            "$ss31withUnsafeCurrentTaskNonsending4bodyxxSctSgYaKYCXE_tYaKlF",
        ] { table[name] = .taskLocal }
        for name in ["swift_once", "dispatch_once", "dispatch_once_f", "pthread_once"] { table[name] = .global }
        for name in [
            "sleep", "usleep", "nanosleep", "clock_nanosleep",
            "$ss15ContinuousClockV5sleep5until9toleranceyAB7InstantV_s8DurationVSgtYaKF",
            "$ss15SuspendingClockV5sleep5until9toleranceyAB7InstantV_s8DurationVSgtYaKF",
            "$sScTss5NeverORszABRs_rlE5sleep11nanosecondsys6UInt64V_tYaKFZ",
            "$sScTss5NeverORszABRs_rlE5sleepyys6UInt64VYaFZ",
            "$ss5ClockPsE5sleep3for9tolerancey8DurationQz_AGSgtYaKFs010ContinuousA0V_Tg5",
            "$ss5ClockPsE5sleep3for9tolerancey8DurationQz_AGSgtYaKFs010SuspendingA0V_Tg5",
        ] { table[name] = .sleep }
        for name in [
            "clock_gettime", "clock_gettime_nsec_np", "gettimeofday", "time", "mach_absolute_time",
            "mach_approximate_time", "mach_continuous_time", "swift_get_time", "CFAbsoluteTimeGetCurrent",
            "$ss15ContinuousClockV3nowAB7InstantVvgZ", "$ss15ContinuousClockV3nowAB7InstantVvg",
            "$ss15ContinuousClockV7InstantV3nowADvgZ",
            "$ss15SuspendingClockV3nowAB7InstantVvgZ", "$ss15SuspendingClockV3nowAB7InstantVvg",
            "$ss15SuspendingClockV7InstantV3nowADvgZ",
        ] { table[name] = .clock }
        for name in [
            "swift_stdlib_random", "arc4random", "arc4random_buf", "arc4random_uniform", "getentropy", "getrandom",
            "rand", "random", "SecRandomCopyBytes", "CCRandomGenerateBytes",
            "$ss27SystemRandomNumberGeneratorV4nexts6UInt64VyF",
        ] { table[name] = .random }
        for name in [
            "getenv", "secure_getenv", "setenv", "unsetenv", "_NSGetEnviron", "_NSGetArgv", "_NSGetArgc", "getcwd",
            "chdir", "getpid", "getppid", "getuid", "geteuid", "getgid", "getegid", "getlogin_r", "gethostname",
            "uname", "sysconf", "sysctl", "sysctlbyname",
            "$ss11CommandLineO9argumentsSaySSGvgZ", "$ss11CommandLineO9argumentsSaySSGvsZ",
            "$ss11CommandLineO9argumentsSaySSGvMZ", "$ss11CommandLineO4argcs5Int32VvgZ",
            "$ss11CommandLineO10unsafeArgvSpySpys4Int8VGSgGvgZ", "$ss8readLine16strippingNewlineSSSgSb_tF",
        ] { table[name] = .environment }
        for name in [
            "open", "openat", "fopen", "opendir", "stat", "lstat", "access", "mkdir", "mkdirat", "unlink", "unlinkat",
            "rmdir", "rename", "renameat", "renamex_np", "symlink", "readlink", "realpath", "realpath$DARWIN_EXTSN",
            "utimensat", "truncate", "glob", "statfs", "mkstemp", "mkdtemp", "dlopen", "dlsym",
        ] { table[name] = .files }
        for name in ["socket", "connect", "getaddrinfo", "gethostbyname", "nw_connection_create"] {
            table[name] = .connection
        }
        for name in ["bind", "listen", "accept", "nw_listener_create"] { table[name] = .listening }
        for name in ["posix_spawn", "posix_spawnp", "fork", "vfork", "execve", "execvp", "system", "popen"] {
            table[name] = .spawn
        }
        for name in ["kill", "waitpid", "wait4"] { table[name] = .signal }
        return table
    }()

    private static let members: [(prefix: String, part: String, act: Act)] = [
        ("$sScT", "5sleep", .sleep),
        ("$ss15ContinuousClockV", "5sleep", .sleep),
        ("$ss15SuspendingClockV", "5sleep", .sleep),
        ("$s10Foundation6ThreadC", "5sleep", .sleep),
        ("$ss15ContinuousClockV", "3now", .clock),
        ("$ss15SuspendingClockV", "3now", .clock),
        ("$ss15ContinuousClockVABycfC", "", .clock),
        ("$ss15SuspendingClockVABycfC", "", .clock),
        ("$ss5ClockPs", "continuous", .clock),
        ("$ss5ClockPs", "suspending", .clock),
        ("$s8Dispatch", "TimeV3now", .clock),
        ("$s20FoundationEssentials4DateV", "3now", .date),
        ("$s10Foundation4DateV", "3now", .date),
        ("$s20FoundationEssentials4DateVACycfC", "", .date),
        ("$s10Foundation4DateVACycfC", "", .date),
        ("$s20FoundationEssentials4UUIDVACycfC", "", .random),
        ("$s10Foundation4UUIDVACycfC", "", .random),
        ("$sS", "6random2in", .random),
        ("$ss", "6random2in", .random),
        ("$sSbs", "6random", .random),
        ("$sS", "8shuffled", .random),
        ("$sS", "7shuffle", .random),
        ("$sS", "13randomElement", .random),
        ("$s10Foundation7ProcessC", "cfc", .spawn),
        ("$s10Foundation7ProcessC", "3run", .spawn),
        ("$s20FoundationNetworking10URLSessionC", "", .connection),
    ]

    private static let foundation: [(suffix: String, act: Act)] = [
        ("4DateVACycfC", .date), ("4DateV3nowACvgZ", .date), ("4UUIDVACycfC", .random),
    ]
}
