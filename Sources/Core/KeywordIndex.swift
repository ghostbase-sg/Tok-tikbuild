import Foundation

/// Aho–Corasick over normalized Characters. A feed caption or a rendered
/// comment is scanned once, even with 500 overlapping words and phrases.
struct KeywordIndex {
    private struct Edge: Hashable {
        let start: Int
        let character: Character
    }
    private struct Node {
        var fallback = 0
        var shorterMatch = 0
        var length = 0
    }
    private var transitions: [Edge:Int] = [:]
    private var nodes: [Node] = []
    var isEmpty: Bool { transitions.isEmpty }

    init(_ values: [String]) {
        guard !values.isEmpty else { return }
        nodes.append(Node())
        var levels: [[Edge]] = []
        for raw in values {
            var node = 0
            var length = 0
            for character in normal(raw) {
                let edge = Edge(start:node,character:character)
                if let existing = transitions[edge] {
                    node = existing
                } else {
                    node = nodes.count
                    transitions[edge] = node
                    nodes.append(Node())
                    if levels.count == length { levels.append([]) }
                    levels[length].append(edge)
                }
                length += 1
            }
            nodes[node].length = length
        }
        // Visiting in depth order makes the longest matching suffix available
        // before any edge leading to a longer phrase is processed.
        for level in levels.dropFirst() {
            for edge in level {
                guard let target = transitions[edge] else { continue }
                let fallback = advance(nodes[edge.start].fallback,edge.character)
                let match = nodes[fallback].length > 0 ? fallback:nodes[fallback].shorterMatch
                nodes[target].fallback = fallback
                nodes[target].shorterMatch = match
            }
        }
    }

    private func advance(_ start: Int,_ character: Character) -> Int {
        var node = start
        while true {
            if let next = transitions[Edge(start:node,character:character)] { return next }
            if node == 0 { return 0 }
            node = nodes[node].fallback
        }
    }

    func matches(_ value: String,wholeWords: Bool) -> Bool {
        guard !isEmpty, !value.isEmpty else { return false }
        var state = 0
        if !wholeWords {
            for ch in value {
                state = advance(state,ch)
                if nodes[state].length > 0 || nodes[state].shorterMatch != 0 { return true }
            }
            return false
        }
        func letter(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }
        let input = Array(value)
        for (i,ch) in input.enumerated() {
            state = advance(state,ch)
            var found = nodes[state].length > 0 ? state:nodes[state].shorterMatch
            guard found != 0, i+1 == input.count || !letter(input[i+1]) else { continue }
            while found != 0 {
                let before = i - nodes[found].length
                if before < 0 || !letter(input[before]) { return true }
                found = nodes[found].shorterMatch
            }
        }
        return false
    }
}
