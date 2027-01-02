import Standard_Library_Extensions

extension `Object Code` {
    internal final class Program {
        private let images: [Image]
        let exports: [String: Entry]
        private let parts: [Parts]
        private var bodies: [Entry: Body] = [:]
        private var inputs: [Entry: Set<Location>?] = [:]
        private var loops: [Entry: [UInt64: Body.Loop]] = [:]

        init(_ images: [Image]) {
            self.images = images
            var exports: [String: Entry] = [:]
            for (index, image) in images.enumerated() {
                for (name, address) in image.exports where exports[name] == nil { exports[name] = Entry(image: index, address: address) }
            }
            self.exports = exports
            parts = images.map { Parts($0.unit.functions) }
        }
    }
}

extension `Object Code`.Program {
    private static let mark = "$s3CPUAAO6SecretO"

    var roots: [(entry: Entry, body: Body)] {
        images.enumerated().flatMap { index, image in
            let starts = image.marks.filter { $0.value.contains { !$0.isRelease } }.keys.compactMap { address -> UInt64? in
                guard let function = image.unit.function(covering: address) else { return image.start(before: address) }
                return function.name.range(of: Self.mark) == nil ? owner(of: function.start, in: index) : nil
            }
            return Set(starts).sorted().compactMap { start in
                let entry = Entry(image: index, address: start)
                return body(entry).map { (entry, $0) }
            }
        }
    }

    func callers(of callees: Set<Entry>) -> [(entry: Entry, body: Body)] {
        Set(calls(to: callees).filter { !$0.isMark }.map({ $0.caller })).sorted { ($0.image, $0.address) < ($1.image, $1.address) }.compactMap { entry in
            body(entry).map { (entry, $0) }
        }
    }

    private func calls(to callees: Set<Entry>) -> [(caller: Entry, callee: Entry, site: Entry, isMark: Bool)] {
        images.enumerated().flatMap { index, image in
            image.unit.sites.compactMap { site -> (caller: Entry, callee: Entry, site: Entry, isMark: Bool)? in
                let target: `Object Code`.Target
                switch site.target {
                case .indirect: return nil
                case .address(let address): target = .address(address)

                case .symbol(let name, let isLocal):
                    let local = isLocal ? image.unit.functions.first { $0.name == name }?.start : nil
                    target = local.map(`Object Code`.Target.address) ?? .symbol(name, 0)
                }
                let at = Entry(image: index, address: site.address)
                let resolved = resolve(target, from: at)
                guard let callee = address(of: resolved.region, offset: resolved.offset), callees.contains(callee) else { return nil }
                let caller = image.unit.functions[site.function]
                return (Entry(image: index, address: owner(of: caller.start, in: index)), callee, at, caller.name.range(of: Self.mark) != nil)
            }
        }
    }

    func judged(by judges: Set<Entry>, of open: Set<Entry>) -> Set<Entry> {
        let calls = Dictionary(grouping: calls(to: open), by: { $0.callee })
        let other = reached(besides: Set(calls.values.joined().map({ $0.site })), of: open)
        let reached = open.filter { !other.contains($0) && calls[$0]?.allSatisfy { judges.contains($0.caller) } == true }
        var judged: Set<Entry> = []
        var isStable = false
        while !isStable {
            isStable = true
            for entry in reached where !judged.contains(entry) {
                guard calls[entry]?.contains(where: { !open.contains($0.caller) || judged.contains($0.caller) }) == true else { continue }
                judged.insert(entry)
                isStable = false
            }
        }
        return judged
    }

    private func reached(besides sites: Set<Entry>, of entries: Set<Entry>) -> Set<Entry> {
        var reached: Set<Entry> = []
        for (index, image) in images.enumerated() {
            for (address, relocation) in image.relocations {
                let targets: [Entry] =
                    switch relocation.target {
                    case .address(let target): [Entry(image: index, address: target), Entry(image: index, address: target &+ 4)]
                    case .symbol(let name, _): [exports[name]].compactMap({ $0 })
                    }
                let named = targets.filter(entries.contains)
                guard !named.isEmpty, !sites.contains(Entry(image: index, address: image.isARM ? address : address &- 1)) else { continue }
                reached.formUnion(named)
            }
        }
        for (index, held) in Dictionary(grouping: entries, by: { $0.image }) {
            guard let transfers = images[index].transfers(to: Set(held.map({ $0.address }))) else {
                reached.formUnion(held)
                continue
            }
            for (address, target) in transfers where !sites.contains(Entry(image: index, address: address)) {
                reached.insert(Entry(image: index, address: target))
            }
        }
        return reached
    }

    private func owner(of start: UInt64, in image: Int) -> UInt64 { parts[image].owners[start] ?? start }

    func holds(_ address: UInt64, in entry: Entry) -> Bool {
        let image = images[entry.image]
        return (image.unit.function(covering: address).map { owner(of: $0.start, in: entry.image) } ?? image.start(before: address)) == entry.address
    }

    func image(of entry: Entry) -> `Object Code`.Image { images[entry.image] }

    func resolve(_ target: `Object Code`.Target, from entry: Entry) -> (region: `Object Code`.Region, offset: Int64) {
        switch target {
        case .address(let address):
            let image = image(of: entry)
            let section = image.section(at: address)
            guard section?.isCode == true else {
                return (.section(entry.image, at: section?.start), Int64(bitPattern: address &- (section?.start ?? 0)))
            }
            let start = image.unit.function(covering: address)?.start ?? address
            return (.code(entry.image, at: start), Int64(bitPattern: address &- start))

        case .symbol(let name, let addend):
            if let export = exports[name] {
                return resolve(.address(export.address &+ UInt64(bitPattern: addend)), from: export)
            }
            return (name.hasSuffix("_swiftEmptyArrayStorage") ? .emptyArray : .symbol(name), addend)
        }
    }

    func address(of region: `Object Code`.Region, offset: Int64) -> Entry? {
        switch region.kind {
        case .section(let image, let start?), .code(let image, let start?):
            return Entry(image: image, address: start &+ UInt64(bitPattern: offset))

        default: return nil
        }
    }

    func isNumber(at region: `Object Code`.Region, offset: Int64) -> Bool {
        guard let entry = address(of: region, offset: offset) else { return false }
        let image = image(of: entry)
        guard let section = image.section(at: entry.address), !section.isCode else { return false }
        let word = (entry.address..<entry.address &+ 8)
        guard !word.contains(where: { image.relocations[$0] != nil }) else { return false }
        return section.isConstant || section.bytes.dropFirst(Int(entry.address &- section.start)).prefix(8).contains { $0 != 0 }
    }

    func leads(to place: `Object Code`.Place) -> Bool {
        guard place.isExact, place.region.isGlobal else { return false }
        if case .symbol = place.region.kind { return false }
        guard let entry = address(of: place.region, offset: place.offset) else { return false }
        let image = image(of: entry)
        return image.section(at: entry.address)?.isCode == true || image.relocations[entry.address] != nil
    }

    func callee(at region: `Object Code`.Region, offset: Int64) -> (entry: Entry, body: Body)? {
        guard let entry = address(of: region, offset: offset), let body = body(entry) else { return nil }
        return (entry, body)
    }

    private func body(_ entry: Entry) -> Body? {
        if let body = bodies[entry] { return body }
        let image = image(of: entry)
        guard let function = image.function(from: entry.address) else { return nil }
        let parts = parts[entry.image]
        var owners = [entry.address]
        var body = Body(function, resumed: parts.resumed[entry.address] ?? [], in: image)
        while let owner = body.targets.lazy.compactMap({ parts.owners[$0] }).first(where: { !owners.contains($0) }), body.isAsync {
            owners.append(owner)
            body = Body(function, resumed: owners.flatMap { parts.resumed[$0] ?? [] }, in: image)
        }
        bodies[entry] = body
        return body
    }
}

extension `Object Code`.Program {
    func loops(_ entry: Entry, _ body: Body) -> [UInt64: Body.Loop] {
        if let loops = loops[entry] { return loops }
        let found = body.loops(isARM: image(of: entry).isARM)
        loops[entry] = found
        return found
    }

    func inputs(_ entry: Entry, _ body: Body) -> Set<`Object Code`.Location> {
        let all = Set(body.passed(isARM: image(of: entry).isARM))
        let kept = image(of: entry).isARM ? body.handedThrough : []
        if let held = inputs[entry] { return held ?? all }
        inputs[entry] = .some(nil)
        var live: [UInt64: Set<`Object Code`.Location>] = [:]
        var isStable = false
        while !isStable {
            isStable = true
            var next: Set<`Object Code`.Location> = []
            for instruction in body.instructions.reversed() {
                next = needed(before: instruction, next: next, in: body, live: live, all: all, kept: kept, entry: entry)
                guard body.leaders.contains(instruction.address), live[instruction.address] != next else { continue }
                live[instruction.address] = next
                isStable = false
            }
        }
        let result = (live[entry.address] ?? all).intersection(all)
        inputs[entry] = result
        return result
    }

    private func needed(
        before instruction: `Object Code`.Instruction,
        next: Set<`Object Code`.Location>,
        in body: Body,
        live: [UInt64: Set<`Object Code`.Location>],
        all: Set<`Object Code`.Location>,
        kept: Set<`Object Code`.Location>,
        entry: Entry
    ) -> Set<`Object Code`.Location> {
        let isARM = image(of: entry).isARM
        let clobbered = `Object Code`.Call.Convention.clobbered(isARM: isARM)
        let context = body.isAsync ? [`Object Code`.Call.Convention.context(isARM: isARM)] : []
        func read(_ target: `Object Code`.Target) -> Set<`Object Code`.Location> {
            let resolved = resolve(target, from: entry)
            if case .symbol(let name) = resolved.region.kind {
                return `Object Code`.Secret.Callee(name).reads(isARM: isARM).map(Set.init) ?? all
            }
            return callee(at: resolved.region, offset: resolved.offset).map(inputs) ?? all
        }
        func jumped(_ target: `Object Code`.Target) -> Set<`Object Code`.Location> {
            guard let address = body.inside(target) else { return read(target) }
            return live[address] ?? []
        }
        var held: Set<`Object Code`.Location>
        switch instruction.control {
        case .next: held = next
        case .jump(let target): held = jumped(target).union(context)
        case .branch(let target, let conditions, _): held = next.union(jumped(target)).union(conditions).union(context)
        case .call(let target): held = next.subtracting(clobbered).union(read(target))
        case .callValue(let location): held = next.subtracting(clobbered).union(all).union([location])
        case .jumpValue(let location): held = live.values.reduce(all) { $0.union($1) }.union([location])
        case .end: held = kept
        case .trap: held = []
        }
        for effect in instruction.effects.reversed() {
            held.subtract(effect.writes)
            held.formUnion(isSaving(effect, in: body, isARM: isARM) ? [] : effect.reads)
        }
        for mark in image(of: entry).marks[instruction.address] ?? [] where mark.isRelease || !mark.isWord {
            held.insert(.general(mark.register))
        }
        return held
    }

    private func isSaving(_ effect: `Object Code`.Effect, in body: Body, isARM: Bool) -> Bool {
        let stack = `Object Code`.Call.Convention.stack(isARM: isARM)
        guard case .store(let from, let place, _) = effect, place.base == stack else { return false }
        guard isARM else { return from == [.general(13)] && place.displacement == 0 }
        return from == [.general(20)] && !body.isRead(slot: place.displacement, from: stack, beyond: .general(20))
    }
}
