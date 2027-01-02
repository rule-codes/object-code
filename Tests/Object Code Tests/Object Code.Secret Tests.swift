import Object_Code
import Testing

enum `Object Code.Secret Tests` {}

extension `Object Code.Secret Tests` {
    @Suite
    struct Test {
        @Suite struct Unit {}
        @Suite struct `Edge Case` {}
    }

    static let objects = [
        `Object Code.Secret Fixture`.elfAMD64, `Object Code.Secret Fixture`.elfAArch64, `Object Code.Secret Fixture`.machOArm64,
    ]

    static let loops = [
        `Object Code.Secret Fixture`.loopsELFAMD64, `Object Code.Secret Fixture`.loopsELFAArch64, `Object Code.Secret Fixture`.loopsMachOArm64,
    ]

    static func verdict(_ function: String, in object: [UInt8]) throws -> `Object Code`.Secret.Verdict {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "fixture.o", bytes: object)])
        return try #require(verdicts.first { $0.function == function || $0.function == "_" + function })
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a branch, an address and a division on a secret are each found at their line`(object: [UInt8]) throws {
        for (function, kind, line) in [
            ("branch_leak", `Object Code`.Secret.Finding.Kind.branch, 8), ("address_leak", .address, 10), ("time_leak", .time, 12),
            ("memory_leak", .branch, 23), ("stack_leak", .address, 25),
        ] {
            let verdict = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(verdict.findings.map(\.kind) == [kind], "\(function)")
            #expect(verdict.findings.first?.function == verdict.function)
            #expect(verdict.findings.first?.line?.line == UInt64(line), "\(function)")
            #expect(!verdict.isClean)
        }
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `the repaired form of each leak passes`(object: [UInt8]) throws {
        for function in [
            "branch_repaired", "address_repaired", "time_repaired", "deep_repaired", "memory_repaired", "stack_repaired",
        ] {
            let verdict = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(verdict.isClean, "\(function): \(verdict.findings)")
            #expect(verdict.marks.count == 1)
        }
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a leak two calls deep is named in the function that holds it`(object: [UInt8]) throws {
        let verdict = try `Object Code.Secret Tests`.verdict("deep_leak", in: object)
        #expect(verdict.leaks.map(\.kind) == [.branch])
        #expect(verdict.leaks.first?.function.hasSuffix("inner") == true)
        #expect(verdict.leaks.first?.line?.line == 14)
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a call that cannot be followed is unknown, never clean`(object: [UInt8]) throws {
        let named = try `Object Code.Secret Tests`.verdict("unknown_call", in: object)
        #expect(named.leaks.isEmpty)
        #expect(!named.isClean)
        let symbols = named.unknowns.map { finding in if case .unknown(.call(let symbol)) = finding.kind { symbol } else { "" } }
        #expect(symbols == ["given"] || symbols == ["_given"])
        let pointer = try `Object Code.Secret Tests`.verdict("unknown_value", in: object)
        #expect(pointer.findings.map(\.kind) == [.unknown(.indirect)])
        #expect(!pointer.isClean)
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a read through a pointer of unknown origin is unknown once memory holds a secret`(object: [UInt8]) throws {
        let verdict = try `Object Code.Secret Tests`.verdict("unknown_pointer", in: object)
        #expect(verdict.leaks.isEmpty)
        #expect(verdict.unknowns.contains { $0.kind == .unknown(.pointer) })
        #expect(!verdict.isClean)
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a released value is no longer secret, and its release is shown`(object: [UInt8]) throws {
        let verdict = try `Object Code.Secret Tests`.verdict("released", in: object)
        #expect(verdict.findings.map(\.kind) == [.release])
        #expect(verdict.isClean)
        #expect(!verdict.escapes)
        #expect(try `Object Code.Secret Tests`.verdict("time_repaired", in: object).escapes)
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    @Test(arguments: `Object Code.Secret Tests`.loops)
    func `a secret written by a loop reaches as far as the loop's turns, and no further`(object: [UInt8]) throws {
        for (function, line) in [("nested", 10), ("paired", 12)] {
            let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
            #expect(repaired.isClean, "\(function): \(repaired.findings)")
            let leak = try `Object Code.Secret Tests`.verdict(function + "_leak", in: object)
            #expect(leak.findings.map(\.kind) == [.branch], "\(function)")
            #expect(leak.findings.first?.line?.line == UInt64(line), "\(function)")
        }
    }

    @Test
    func `a copy whose limit is a sum of two values that limit each other ends where they end together`() throws {
        let object = `Object Code.Secret Fixture`.boundsELFAMD64
        let repaired = try `Object Code.Secret Tests`.verdict("copied_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        for function in ["copied_leak", "copied_far"] {
            let leak = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(leak.findings.contains { $0.kind == .branch }, "\(function)")
        }
    }

    @Test(arguments: ["capped", "masked"])
    func `a bound that is no constant ends a write as far as it reaches, and no further`(function: String) throws {
        let object = `Object Code.Secret Fixture`.limitsELFAMD64
        let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict(function + "_leak", in: object)
        #expect(leak.findings.contains { $0.kind == .branch })
    }

    @Test(arguments: ["counted", "resumed", "strided"])
    func `a loop left by counting down, at a held limit or below one writes as far as its last turn`(function: String) throws {
        let object = `Object Code.Secret Fixture`.exitsELFAMD64
        let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict(function + "_leak", in: object)
        #expect(leak.findings.contains { $0.kind == .branch })
    }

    @Test(arguments: ["entered", "above"])
    func `a loop entered in its middle, and a copy kept above a limit, write no further than they do`(function: String) throws {
        let object = `Object Code.Secret Fixture`.enteredELFAMD64
        let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict(function + "_leak", in: object)
        #expect(leak.findings.contains { $0.kind == .branch })
    }

    @Test
    func `a copy whose counter starts below zero and ends there writes no further than the room left`() throws {
        let object = `Object Code.Secret Fixture`.turnedELFARM64
        let repaired = try `Object Code.Secret Tests`.verdict("turned_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("turned_leak", in: object)
        #expect(leak.findings.contains { $0.kind == .branch })
    }

    @Test(arguments: ["bytes", "words", "tail", "zero"])
    func `the loops that copy what is left of a block write no further than its end`(form: String) throws {
        let object = `Object Code.Secret Fixture`.tailsELFARM64
        let repaired = try `Object Code.Secret Tests`.verdict("\(form)_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("\(form)_leak", in: object)
        #expect(leak.findings.contains { $0.kind == .branch })
    }

    @Test(arguments: [`Object Code.Secret Fixture`.unalignedELFAMD64, `Object Code.Secret Fixture`.unalignedELFARM64])
    func `a copy that is not aligned moves each byte's secret and no other`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("unaligned_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("unaligned_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.reusedELFAMD64, `Object Code.Secret Fixture`.reusedELFARM64])
    func `a byte written over a secret on the stack is public and its neighbour is not`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("reused_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("reused_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.reusedELFAMD64, `Object Code.Secret Fixture`.reusedELFARM64])
    func `a read through one of several pointers reaches no word beyond the last`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("chosen_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("chosen_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.countedELFAMD64, `Object Code.Secret Fixture`.countedELFARM64])
    func `a mark that says its length reaches no byte beyond it`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("counted_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        #expect(repaired.marks.count == 1)
        let leak = try `Object Code.Secret Tests`.verdict("counted_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.spilledELFAMD64, `Object Code.Secret Fixture`.spilledELFARM64])
    func `a loop whose counter goes through the stack is bounded by its limit`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("spilled_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("spilled_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.spilledELFAMD64, `Object Code.Secret Fixture`.spilledELFARM64])
    func `a counter that starts above zero reaches nothing before its start`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("offset_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("offset_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.contextELFAMD64, `Object Code.Secret Fixture`.contextELFARM64])
    func `a function that keeps its context on the stack writes through it`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("context_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("context_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [`Object Code.Secret Fixture`.stackedELFAMD64, `Object Code.Secret Fixture`.stackedELFARM64])
    func `a pointer that the caller passes on the stack has a known origin`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("stacked_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("stacked_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: `Object Code.Secret Tests`.loops)
    func `the caller of a function that marks and returns a secret is checked too`(object: [UInt8]) throws {
        #expect(try `Object Code.Secret Tests`.verdict("marked", in: object).escapes)
        let leak = try `Object Code.Secret Tests`.verdict("caller_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
        #expect(leak.findings.first?.function == leak.function)
        #expect(leak.marks.isEmpty)
        #expect(try `Object Code.Secret Tests`.verdict("caller_repaired", in: object).isClean)
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    static let suspended = [`Object Code.Secret Fixture`.suspendedELFAMD64, `Object Code.Secret Fixture`.suspendedELFARM64]

    static func suspended(_ function: String, in object: [UInt8]) throws -> `Object Code`.Secret.Verdict {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "suspended.o", bytes: object)])
        return try #require(verdicts.first { $0.function.contains("\(function)y") })
    }

    @Test(arguments: suspended, ["held", "returned", "inside", "turned", "awaited"])
    func `an async function is followed after it suspends, and into the async functions it calls`(object: [UInt8], form: String) throws {
        let repaired = try Self.suspended("\(form)_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        #expect(repaired.escapes)
        #expect(repaired.marks.count == 1)
        let leak = try Self.suspended("\(form)_leak", in: object)
        #expect(!leak.findings.isEmpty)
        #expect(leak.findings.allSatisfy { $0.kind == .branch }, "\(leak.findings)")
    }

    @Test(arguments: suspended)
    func `an async closure that is given a secret is unknown, never clean`(object: [UInt8]) throws {
        let verdict = try Self.suspended("called_unknown", in: object)
        #expect(verdict.findings.map(\.kind) == [.unknown(.indirect)])
        #expect(!verdict.isClean)
    }
}

extension `Object Code.Secret Tests`.Test.`Edge Case` {
    @Test(arguments: `Object Code.Secret Tests`.loops)
    func `a jump table does not lead back to the entry, so the stack keeps its place`(object: [UInt8]) throws {
        let verdict = try `Object Code.Secret Tests`.verdict("table_repaired", in: object)
        #expect(verdict.isClean, "\(verdict.findings)")
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a leak inside functions that call each other is found`(object: [UInt8]) throws {
        let verdict = try `Object Code.Secret Tests`.verdict("recursive_leak", in: object)
        #expect(verdict.leaks.contains { $0.kind == .branch && $0.line?.line == 28 })
        #expect(verdict.unknowns.isEmpty)
    }

    @Test(arguments: `Object Code.Secret Tests`.objects)
    func `a secret, and a pointer to one, in the register of a thrown error is followed over a call that does not throw`(object: [UInt8]) throws {
        let leak = try `Object Code.Secret Tests`.verdict("kept_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
        #expect(leak.findings.first?.line?.line == 38)
        let repaired = try `Object Code.Secret Tests`.verdict("kept_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        #expect(repaired.escapes)
    }

    @Test
    func `an object without a mark has no verdict`() throws {
        let object = `Object Code.Graph ELF Tests`.object()
        #expect(try `Object Code`.Secret.verdicts(reading: [(label: "f.o", bytes: object)]).isEmpty)
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    @Test(arguments: [`Object Code.Secret Fixture`.storedELFAMD64, `Object Code.Secret Fixture`.storedELFAArch64])
    func `a call through a stored pointer is followed into each function it can hold`(object: [UInt8]) throws {
        for function in ["stored", "either"] {
            let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
            #expect(repaired.isClean, "\(function): \(repaired.findings)")
            let leak = try `Object Code.Secret Tests`.verdict(function + "_leak", in: object)
            #expect(leak.findings.map(\.kind) == [.branch], "\(function)")
            #expect(leak.findings.first?.function == "odd", "\(function)")
        }
    }

    @Test(
        arguments: [`Object Code.Secret Fixture`.renewedELFAMD64, `Object Code.Secret Fixture`.renewedELFAArch64],
        [
            (form: "nameless", kind: `Object Code`.Secret.Finding.Kind.branch), ("masked", .branch), ("zero", .branch),
            ("again", .unknown(.call("given"))), ("destroyed", .unknown(.indirect)), ("cast", .branch), ("array", .branch),
        ]
    )
    func `a step that only looked as if it reached a secret is none, and the one beside it that does is found`(
        object: [UInt8],
        work: (form: String, kind: `Object Code`.Secret.Finding.Kind)
    ) throws {
        let repaired = try `Object Code.Secret Tests`.verdict(work.form + "_repaired", in: object)
        #expect(repaired.findings.isEmpty, "\(work.form): \(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict(work.form + "_leak", in: object)
        #expect(leak.findings.contains { $0.kind == work.kind }, "\(work.form): \(leak.findings)")
    }

    @Test(arguments: [`Object Code.Secret Fixture`.handedELFAMD64, `Object Code.Secret Fixture`.handedELFAArch64])
    func `a function that calls what its caller gives is judged in its callers, and in itself where it has others or none`(
        object: [UInt8]
    ) throws {
        for function in ["handed", "further", "handed_repaired", "stored_caller", "jumped_caller"] {
            let verdict = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(verdict.findings.isEmpty, "\(function): \(verdict.findings)")
        }
        let leak = try `Object Code.Secret Tests`.verdict("handed_leak", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
        #expect(leak.findings.first?.function == "odd")
        for function in ["alone", "stored", "around", "jumped"] {
            let verdict = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(verdict.findings.map(\.kind) == [.unknown(.indirect)], "\(function): \(verdict.findings)")
        }
    }

    @Test(arguments: [`Object Code.Secret Fixture`.handedELFAMD64, `Object Code.Secret Fixture`.handedELFAArch64])
    func `a mark in a function that has no symbol is followed, and so are its callers`(object: [UInt8]) throws {
        for function in ["code after around_hidden", "around_hidden"] {
            let verdict = try `Object Code.Secret Tests`.verdict(function, in: object)
            #expect(verdict.findings.map(\.kind) == [.branch], "\(function): \(verdict.findings)")
            #expect(verdict.findings.first?.line?.line == 28)
        }
    }

    @Test(arguments: [`Object Code.Secret Fixture`.spawnedELFAMD64, `Object Code.Secret Fixture`.spawnedELFAArch64])
    func `a new task is followed, and a secret it is not given is no finding`(object: [UInt8]) throws {
        let repaired = try `Object Code.Secret Tests`.verdict("$s1F15beside_repairedys6UInt64VAD_ADtYaF", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        let leak = try `Object Code.Secret Tests`.verdict("$s1F11beside_leakys6UInt64VAD_ADtYaF", in: object)
        #expect(leak.findings.map(\.kind) == [.branch])
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    @Test(arguments: [`Object Code.Secret Fixture`.chosenELFAMD64, `Object Code.Secret Fixture`.chosenELFAArch64])
    func `a call through a register that holds one of a few functions is followed into each`(object: [UInt8]) throws {
        #expect(try `Object Code.Secret Tests`.verdict("chosen_repaired", in: object).isClean)
        #expect(try `Object Code.Secret Tests`.verdict("chosen_leak", in: object).findings.map(\.kind) == [.branch])
    }
}

extension `Object Code.Secret Tests`.Test.Unit {
    @Test(arguments: [`Object Code.Secret Fixture`.heldELFAMD64, `Object Code.Secret Fixture`.heldELFAArch64])
    func `a secret stored through a pointer that may lead to code or the empty array does not stay there`(object: [UInt8]) throws {
        for function in ["empty", "code"] {
            let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
            #expect(repaired.isClean, "\(function): \(repaired.findings)")
            #expect(try `Object Code.Secret Tests`.verdict(function + "_leak", in: object).findings.map(\.kind) == [.branch], "\(function)")
        }
    }

    @Test(
        arguments: [
            ("turn", 10_000, 4_000_000), ("spread", 20_000_000, 700),
        ],
        [`Object Code.Secret Fixture`.heldELFAMD64, `Object Code.Secret Fixture`.heldELFAArch64]
    )
    func `a recursive function and memory that holds one secret throughout stay within a small limit`(
        work: (function: String, steps: Int, bound: Int),
        object: [UInt8]
    ) throws {
        let verdicts = try `Object Code`.Secret.verdicts(reading: [(label: "held.o", bytes: object)], steps: work.steps, bound: work.bound)
        let repaired = try #require(verdicts.first { $0.function == work.function + "_repaired" })
        #expect(repaired.isClean, "\(repaired.findings)")
        #expect(verdicts.first { $0.function == work.function + "_leak" }?.findings.map(\.kind) == [.branch])
    }

    @Test(arguments: [
        "thrown", "result", "renewed", "below", "capped", "saved", "element", "counted", "locks", "witness",
        "index", "elements", "handed", "tag", "number", "field", "last", "length", "stride",
    ])
    func `memory and exits that hold no secret stay apart from those that do`(function: String) throws {
        let object = `Object Code.Secret Fixture`.partedELFAArch64
        let repaired = try `Object Code.Secret Tests`.verdict(function + "_repaired", in: object)
        #expect(repaired.isClean, "\(repaired.findings)")
        #expect(try !`Object Code.Secret Tests`.verdict(function + "_leak", in: object).isClean)
    }

    @Test
    func `a count that may be smaller than what is taken from it has no lower bound`() throws {
        let verdict = try `Object Code.Secret Tests`.verdict("capped_short_leak", in: `Object Code.Secret Fixture`.partedELFAArch64)
        #expect(verdict.unknowns.map(\.kind) == [.unknown(.extent)])
    }
}
