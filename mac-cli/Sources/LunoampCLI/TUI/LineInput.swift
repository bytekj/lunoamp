/// One line of typed text: the search box and the new playlist's name.
struct LineInput {
    enum Event { case changed, submit, cancel, ignored }

    var text = ""

    mutating func handle(_ key: Key) -> Event {
        switch key {
        case .char(let ch):
            text.append(ch)
            return .changed
        case .backspace:
            guard !text.isEmpty else { return .ignored }
            text.removeLast()
            return .changed
        case .enter:
            return .submit
        case .escape:
            return .cancel
        default:
            return .ignored
        }
    }
}
