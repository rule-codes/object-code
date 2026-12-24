import Standard_Library_Extensions

extension `Object Code` {
    internal final class Program {
        let images: [Image]
        let exports: [String: Entry]
        private var bodies: [Entry: Body] = [:]
        private var inputs: [Entry: Set<Location>?] = [:]

        init(_ images: [Image]) {
            self.images = images
            var exports: [String: Entry] = [:]
            for (index, image) in images.enumerated() {
                for (name, address) in image.exports where exports[name] == nil { exports[name] = Entry(image: index, address: address) }
            }
            self.exports = exports
        }
    }
}

extension `Object Code`.Program {
    private static let mark = "$s3CPUAAO6SecretO"

    var roots: [Entry] {
        images.enumerated().flatMap { index, image -> [Entry] in
            let functions = Set(
                image.marks.filter { $0.value.contains { !$0.isRelease } }.keys.compactMap { address in
                    image.unit.function(at: address).map { image.unit.functions[$0] }.flatMap { function in
                        function.name.range(of: Self.mark) != nil ? nil : function.start
                    }
                }
            )
            return functions.sorted().map { Entry(image: index, address: $0) }
        }
    }

    func resolve(_ target: `Object Code`.Target, in image: Int) -> (region: `Object Code`.Region, offset: Int64) {
        switch target {
        case .address(let address):
            guard let section = images[image].section(at: address) else { return (.section(image, -1), Int64(bitPattern: address)) }
            return (.section(image, section), Int64(bitPattern: address &- images[image].sections[section].start))

        case .symbol(let name, let addend):
            if let entry = exports[name] {
                return resolve(.address(entry.address &+ UInt64(bitPattern: addend)), in: entry.image)
            }
            return (name.hasSuffix("_swiftEmptyArrayStorage") ? .emptyArray : .symbol(name), addend)
        }
    }

    func address(of region: `Object Code`.Region, offset: Int64) -> Entry? {
        guard case .section(let image, let section) = region.kind, section >= 0 else { return nil }
        return Entry(image: image, address: images[image].sections[section].start &+ UInt64(bitPattern: offset))
    }

    func isCode(_ region: `Object Code`.Region) -> Bool {
        guard case .section(let image, let section) = region.kind, section >= 0 else { return false }
        return images[image].sections[section].isCode
    }

    func function(at entry: Entry) -> Int? {
        let unit = images[entry.image].unit
        guard let index = unit.function(at: entry.address), unit.functions[index].start == entry.address else { return nil }
        return index
    }

    func body(_ entry: Entry) -> Body? {
        if let body = bodies[entry] { return body }
        guard let index = function(at: entry) else { return nil }
        let image = images[entry.image]
        let function = image.unit.functions[index]
        guard let section = image.section(at: function.start) else { return nil }
        let body = Body(function, in: image, section: image.sections[section])
        bodies[entry] = body
        return body
    }
}

extension `Object Code`.Program {
    func inputs(_ entry: Entry) -> Set<`Object Code`.Location> {
        let isARM = images[entry.image].isARM
        let all = Set(`Object Code`.Call.Convention.passed(isARM: isARM))
        if let held = inputs[entry] { return held ?? all }
        guard let body = body(entry) else { return all }
        inputs[entry] = .some(nil)
        var live: [UInt64: Set<`Object Code`.Location>] = [:]
        var isStable = false
        while !isStable {
            isStable = true
            var next: Set<`Object Code`.Location> = []
            for instruction in body.instructions.reversed() {
                next = needed(before: instruction, next: next, in: body, live: live, all: all, image: entry.image)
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
        image: Int
    ) -> Set<`Object Code`.Location> {
        let isARM = images[image].isARM
        let clobbered = `Object Code`.Call.Convention.clobbered(isARM: isARM)
        func read(_ target: `Object Code`.Target) -> Set<`Object Code`.Location> {
            let resolved = resolve(target, in: image)
            if case .symbol(let name) = resolved.region.kind {
                return Set(`Object Code`.Secret.Callee(name).reads(isARM: isARM) ?? Array(all))
            }
            guard let entry = address(of: resolved.region, offset: resolved.offset), function(at: entry) != nil else { return all }
            return inputs(entry)
        }
        var held: Set<`Object Code`.Location>
        switch instruction.control {
        case .next: held = next

        case .jump(let target):
            held = if case .address(let address) = target, body.positions[address] != nil { live[address] ?? [] } else { read(target) }

        case .branch(let target, let conditions, _):
            let branched = if case .address(let address) = target, body.positions[address] != nil { live[address] ?? [] } else { read(target) }
            held = next.union(branched).union(conditions)

        case .call(let target): held = next.subtracting(clobbered).union(read(target))
        case .callValue(let location): held = next.subtracting(clobbered).union(all).union([location])
        case .jumpValue(let location): held = live.values.reduce(all) { $0.union($1) }.union([location])
        case .end, .trap: held = []
        }
        for effect in instruction.effects.reversed() {
            held.subtract(effect.writes)
            held.formUnion(isSaving(effect, isARM: isARM) ? [] : effect.reads)
        }
        return held
    }

    private func isSaving(_ effect: `Object Code`.Effect, isARM: Bool) -> Bool {
        guard case .store(let from, let place, _) = effect, place.base == `Object Code`.Call.Convention.stack(isARM: isARM) else { return false }
        return from == [isARM ? .general(20) : .general(13)] && (isARM || place.displacement == 0)
    }
}
