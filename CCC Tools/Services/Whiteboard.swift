import SwiftUI

/// A shared whiteboard. The tutor draws structured items (arrays, grids, graphs, arrows, text) by
/// sending JSON commands; the student draws freehand strokes. Everything lives in a fixed
/// 1000 × 640 virtual space that the view scales to fit.
@Observable
final class Whiteboard {
    static let size = CGSize(width: 1000, height: 640)

    struct Stroke: Identifiable, Hashable {
        let id = UUID()
        var points: [CGPoint]
        var color: Color
        var width: CGFloat
        var byTutor = false
    }

    enum Kind: Hashable {
        case text(String, size: CGFloat)
        case box(CGRect, label: String?)
        case circle(center: CGPoint, r: CGFloat, label: String?)
        case line(from: Anchor, to: Anchor, label: String?, arrow: Bool, dashed: Bool)
        case array(origin: CGPoint, values: [String], cell: CGFloat, label: String?, indices: Bool)
        case grid(origin: CGPoint, rows: [[String]], cell: CGFloat)
        case graph(rect: CGRect, nodes: [String], edges: [Edge], directed: Bool)
    }

    enum Anchor: Hashable {
        case point(CGPoint)
        case item(String)          // an item id, or "graphId.node"
    }

    struct Edge: Hashable {
        var from: String
        var to: String
        var label: String?
    }

    struct Item: Identifiable {
        var id: String
        var kind: Kind
        var color: Color
        var fill: Color?
        var position: CGPoint            // for text / reference
        var highlights: [Int: Color] = [:]          // array cells, graph nodes (by index)
        var cellHighlights: [GridCell: Color] = [:] // grid cells
        var edgeHighlights: [Int: Color] = [:]      // graph edges
        var created = Date.now
    }

    struct GridCell: Hashable { var r: Int; var c: Int }

    private(set) var items: [Item] = []
    var strokes: [Stroke] = []
    /// Increases whenever the student changes the board (used to decide when to send a snapshot).
    private(set) var studentRevision = 0
    private(set) var lastActivity = Date.distantPast
    private var autoID = 0

    // MARK: Student drawing

    func addStroke(_ s: Stroke) {
        strokes.append(s)
        studentRevision += 1
    }

    func undoStroke() {
        if let i = strokes.lastIndex(where: { !$0.byTutor }) {
            strokes.remove(at: i)
            studentRevision += 1
        }
    }

    func erase(near p: CGPoint, radius: CGFloat = 14) {
        let before = strokes.count
        strokes.removeAll { s in !s.byTutor && s.points.contains { hypot($0.x - p.x, $0.y - p.y) < radius } }
        if strokes.count != before { studentRevision += 1 }
    }

    func clearAll() {
        withAnimation(.snappy) {
            items.removeAll()
            strokes.removeAll()
        }
        studentRevision += 1
    }

    var isEmpty: Bool { items.isEmpty && strokes.isEmpty }

    // MARK: Tutor commands

    /// Applies one JSON command line from the tutor. Unknown or malformed commands are ignored.
    func apply(_ line: String) {
        guard let cmd = JSONValue.parse(line.trimmingCharacters(in: .whitespaces)),
              let op = cmd["op"]?.string?.lowercased() else { return }
        lastActivity = .now
        let color = Self.color(cmd["color"]?.string) ?? .primary
        let fill = Self.color(cmd["fill"]?.string)
        let id = cmd["id"]?.string ?? nextID(op)

        func num(_ k: String, _ d: CGFloat = 0) -> CGFloat { Self.number(cmd[k]) ?? d }
        func pt(_ k: String) -> Anchor? {
            if let s = cmd[k]?.string { return .item(s) }
            if let a = cmd[k]?.array, a.count == 2, let x = Self.number(a[0]), let y = Self.number(a[1]) { return .point(CGPoint(x: x, y: y)) }
            return nil
        }
        let label = cmd["label"]?.string

        switch op {
        case "clear":
            withAnimation(.snappy) { items.removeAll(); strokes.removeAll { $0.byTutor } }
        case "erase", "remove", "delete":
            withAnimation(.snappy) { items.removeAll { $0.id == id } }
        case "text", "label", "note":
            upsert(Item(id: id, kind: .text(cmd["text"]?.string ?? label ?? "", size: num("size", 22)),
                        color: color, fill: fill, position: CGPoint(x: num("x"), y: num("y"))))
        case "box", "rect":
            let r = CGRect(x: num("x"), y: num("y"), width: num("w", 120), height: num("h", 60))
            upsert(Item(id: id, kind: .box(r, label: label), color: color, fill: fill, position: r.origin))
        case "circle", "node":
            let c = CGPoint(x: num("x"), y: num("y"))
            upsert(Item(id: id, kind: .circle(center: c, r: num("r", 26), label: label), color: color, fill: fill, position: c))
        case "line", "arrow":
            guard let a = pt("from"), let b = pt("to") else { return }
            upsert(Item(id: id, kind: .line(from: a, to: b, label: label, arrow: op == "arrow" || cmd["arrow"] == .bool(true),
                                            dashed: cmd["dashed"] == .bool(true)),
                        color: color, fill: nil, position: .zero))
        case "array":
            let values = (cmd["values"]?.array ?? []).map(Self.text)
            var item = Item(id: id, kind: .array(origin: CGPoint(x: num("x", 60), y: num("y", 60)), values: values,
                                                 cell: num("cell", values.count > 14 ? 40 : 54), label: label,
                                                 indices: cmd["indices"] != .bool(false)),
                            color: color, fill: fill, position: CGPoint(x: num("x", 60), y: num("y", 60)))
            item.highlights = Self.indexHighlights(cmd["highlight"], default: Self.color(cmd["highlightColor"]?.string) ?? .yellow)
            upsert(item)
        case "grid":
            var rows: [[String]] = []
            for r in cmd["rows"]?.array ?? [] {
                if let s = r.string { rows.append(s.map(String.init)) }
                else if let a = r.array { rows.append(a.map(Self.text)) }
            }
            let maxCols = rows.map(\.count).max() ?? 1
            let fit = min(56, 560 / CGFloat(max(rows.count, 1)), 880 / CGFloat(max(maxCols, 1)))
            var item = Item(id: id, kind: .grid(origin: CGPoint(x: num("x", 60), y: num("y", 60)), rows: rows, cell: num("cell", fit)),
                            color: color, fill: fill, position: CGPoint(x: num("x", 60), y: num("y", 60)))
            item.cellHighlights = Self.cellHighlights(cmd["highlight"], default: Self.color(cmd["highlightColor"]?.string) ?? .yellow)
            upsert(item)
        case "graph", "tree":
            let nodes = (cmd["nodes"]?.array ?? []).map(Self.text)
            let edges: [Edge] = (cmd["edges"]?.array ?? []).compactMap { e in
                guard let a = e.array, a.count >= 2 else { return nil }
                return Edge(from: Self.text(a[0]), to: Self.text(a[1]), label: a.count > 2 ? Self.text(a[2]) : nil)
            }
            let rect = CGRect(x: num("x", 300), y: num("y", 120), width: num("w", 400), height: num("h", 400))
            var item = Item(id: id, kind: .graph(rect: rect, nodes: nodes, edges: edges, directed: cmd["directed"] == .bool(true)),
                            color: color, fill: fill, position: rect.origin)
            item.highlights = Self.nodeHighlights(cmd["highlight"], nodes: nodes, default: Self.color(cmd["highlightColor"]?.string) ?? .yellow)
            upsert(item)
        case "highlight", "mark":
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            let c = Self.color(cmd["color"]?.string) ?? .yellow
            withAnimation(.snappy) {
                switch items[i].kind {
                case .array:
                    if cmd["reset"] == .bool(true) { items[i].highlights = [:] }
                    items[i].highlights.merge(Self.indexHighlights(cmd["indices"] ?? cmd["cells"], default: c)) { $1 }
                case .grid:
                    if cmd["reset"] == .bool(true) { items[i].cellHighlights = [:] }
                    items[i].cellHighlights.merge(Self.cellHighlights(cmd["cells"] ?? cmd["indices"], default: c)) { $1 }
                case .graph(_, let nodes, let edges, _):
                    if cmd["reset"] == .bool(true) { items[i].highlights = [:]; items[i].edgeHighlights = [:] }
                    items[i].highlights.merge(Self.nodeHighlights(cmd["nodes"], nodes: nodes, default: c)) { $1 }
                    for e in cmd["edges"]?.array ?? [] {
                        guard let a = e.array, a.count >= 2 else { continue }
                        let f = Self.text(a[0]), t = Self.text(a[1])
                        if let k = edges.firstIndex(where: { ($0.from == f && $0.to == t) || ($0.from == t && $0.to == f) }) {
                            items[i].edgeHighlights[k] = c
                        }
                    }
                default:
                    items[i].color = c
                }
            }
        case "set", "update":
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            if case .array(let o, var values, let cell, let l, let ind) = items[i].kind,
               let idx = cmd["index"]?.int, idx >= 0 {
                while values.count <= idx { values.append("") }
                values[idx] = Self.text(cmd["value"] ?? "")
                withAnimation(.snappy) { items[i].kind = .array(origin: o, values: values, cell: cell, label: l, indices: ind) }
            } else if case .grid(let o, var rows, let cell) = items[i].kind,
                      let r = cmd["r"]?.int, let c = cmd["c"]?.int, r >= 0, c >= 0, r < rows.count, c < rows[r].count {
                rows[r][c] = Self.text(cmd["value"] ?? "")
                withAnimation(.snappy) { items[i].kind = .grid(origin: o, rows: rows, cell: cell) }
            } else if case .text(_, let size) = items[i].kind, let t = cmd["text"]?.string {
                items[i].kind = .text(t, size: size)
            }
        case "path", "draw":
            let pts: [CGPoint] = (cmd["points"]?.array ?? []).compactMap { p in
                guard let a = p.array, a.count == 2, let x = Self.number(a[0]), let y = Self.number(a[1]) else { return nil }
                return CGPoint(x: x, y: y)
            }
            if pts.count > 1 { strokes.append(Stroke(points: pts, color: color, width: num("width", 4), byTutor: true)) }
        default:
            break
        }
    }

    private func upsert(_ item: Item) {
        withAnimation(.snappy) {
            if let i = items.firstIndex(where: { $0.id == item.id }) {
                var updated = item
                updated.created = items[i].created
                items[i] = updated
            } else {
                items.append(item)
            }
        }
    }

    private func nextID(_ op: String) -> String {
        autoID += 1
        return "\(op)\(autoID)"
    }

    // MARK: Geometry used by both drawing and arrows

    func center(of anchor: Anchor) -> CGPoint? {
        switch anchor {
        case .point(let p): return p
        case .item(let name):
            if let item = items.first(where: { $0.id == name }) { return Self.center(of: item) }
            // "graphId.node"
            let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
            if parts.count == 2, let g = items.first(where: { $0.id == parts[0] }),
               case .graph(let rect, let nodes, _, _) = g.kind, let k = nodes.firstIndex(of: parts[1]) {
                return Self.graphPositions(rect: rect, count: nodes.count)[k]
            }
            // A bare node name inside any graph.
            for g in items {
                if case .graph(let rect, let nodes, _, _) = g.kind, let k = nodes.firstIndex(of: name) {
                    return Self.graphPositions(rect: rect, count: nodes.count)[k]
                }
            }
            return nil
        }
    }

    static func center(of item: Item) -> CGPoint {
        switch item.kind {
        case .text: return item.position
        case .box(let r, _): return CGPoint(x: r.midX, y: r.midY)
        case .circle(let c, _, _): return c
        case .line: return item.position
        case .array(let o, let v, let cell, _, _): return CGPoint(x: o.x + CGFloat(v.count) * cell / 2, y: o.y + cell / 2)
        case .grid(let o, let rows, let cell):
            return CGPoint(x: o.x + CGFloat(rows.first?.count ?? 0) * cell / 2, y: o.y + CGFloat(rows.count) * cell / 2)
        case .graph(let r, _, _, _): return CGPoint(x: r.midX, y: r.midY)
        }
    }

    /// Nodes on a circle (or a line for two), deterministic so arrows can find them.
    static func graphPositions(rect: CGRect, count: Int) -> [CGPoint] {
        guard count > 0 else { return [] }
        if count == 1 { return [CGPoint(x: rect.midX, y: rect.midY)] }
        let r = min(rect.width, rect.height) / 2 - 30
        return (0..<count).map { i in
            let a = -Double.pi / 2 + 2 * Double.pi * Double(i) / Double(count)
            return CGPoint(x: rect.midX + r * cos(a), y: rect.midY + r * sin(a))
        }
    }

    // MARK: Description for the tutor

    /// A short text summary of what the tutor has drawn, so it can refer to and update items.
    var summary: String {
        guard !items.isEmpty || !strokes.isEmpty else { return "The whiteboard is empty." }
        var lines = items.map { item -> String in
            switch item.kind {
            case .text(let t, _): return "- text \(item.id) at (\(Int(item.position.x)),\(Int(item.position.y))): \"\(t.prefix(40))\""
            case .box(let r, let l): return "- box \(item.id) at (\(Int(r.minX)),\(Int(r.minY))) \(Int(r.width))×\(Int(r.height))\(l.map { " \"\($0)\"" } ?? "")"
            case .circle(let c, _, let l): return "- node \(item.id) at (\(Int(c.x)),\(Int(c.y)))\(l.map { " \"\($0)\"" } ?? "")"
            case .line: return "- line \(item.id)"
            case .array(let o, let v, let cell, _, _):
                return "- array \(item.id) at (\(Int(o.x)),\(Int(o.y))) cell \(Int(cell)): [\(v.joined(separator: ","))]"
            case .grid(let o, let rows, let cell):
                return "- grid \(item.id) at (\(Int(o.x)),\(Int(o.y))) cell \(Int(cell)), \(rows.count)×\(rows.first?.count ?? 0)"
            case .graph(let r, let n, let e, _):
                return "- graph \(item.id) in (\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))): nodes \(n.joined(separator: ",")); \(e.count) edges"
            }
        }
        let mine = strokes.filter { !$0.byTutor }.count
        if mine > 0 { lines.append("- plus \(mine) freehand stroke\(mine == 1 ? "" : "s") drawn by the student (see the image)") }
        return "Whiteboard items:\n" + lines.joined(separator: "\n")
    }

    // MARK: Parsing helpers

    static func color(_ name: String?) -> Color? {
        guard let name = name?.lowercased() else { return nil }
        switch name {
        case "red": return Theme.coral
        case "blue": return Theme.sky
        case "green": return Theme.mint
        case "orange", "amber": return Theme.amber
        case "yellow": return .yellow
        case "purple", "violet": return .purple
        case "indigo": return Theme.indigo
        case "pink": return .pink
        case "teal", "cyan": return .teal
        case "gray", "grey": return .gray
        case "black", "white", "default": return .primary
        default: return nil
        }
    }

    static func number(_ v: JSONValue?) -> CGFloat? {
        switch v {
        case .number(let d)?: return CGFloat(d)
        case .string(let s)?: return Double(s).map { CGFloat($0) }
        default: return nil
        }
    }

    static func text(_ v: JSONValue) -> String {
        switch v {
        case .string(let s): return s
        case .number(let d): return d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
        case .bool(let b): return b ? "T" : "F"
        case .null: return ""
        default: return "?"
        }
    }

    private static func indexHighlights(_ v: JSONValue?, default c: Color) -> [Int: Color] {
        var out: [Int: Color] = [:]
        for x in v?.array ?? [] {
            if let i = x.int { out[i] = c }
            else if let a = x.array, a.count == 2, let lo = a[0].int, let hi = a[1].int, lo <= hi, hi - lo < 500 {
                for i in lo...hi { out[i] = c }   // [lo, hi] range
            }
        }
        return out
    }

    private static func cellHighlights(_ v: JSONValue?, default c: Color) -> [GridCell: Color] {
        var out: [GridCell: Color] = [:]
        for x in v?.array ?? [] {
            if let a = x.array, a.count >= 2, let r = a[0].int, let col = a[1].int {
                out[GridCell(r: r, c: col)] = a.count > 2 ? (color(a[2].string) ?? c) : c
            }
        }
        return out
    }

    private static func nodeHighlights(_ v: JSONValue?, nodes: [String], default c: Color) -> [Int: Color] {
        var out: [Int: Color] = [:]
        for x in v?.array ?? [] {
            if let k = nodes.firstIndex(of: text(x)) { out[k] = c }
        }
        return out
    }
}
