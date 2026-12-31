extension `Object Code`.Secret.Mark {
    enum Record {
        case mark(`Object Code`.Secret.Mark)
        case count(register: Int)

        init?(_ text: String) {
            let parts = text.split(separator: " ")
            if parts.count == 2, parts[0] == "count" {
                guard let register = `Object Code`.Secret.Mark.index(of: parts[1]) else { return nil }
                self = .count(register: register)
            } else {
                guard let mark = `Object Code`.Secret.Mark(text) else { return nil }
                self = .mark(mark)
            }
        }
    }
}
