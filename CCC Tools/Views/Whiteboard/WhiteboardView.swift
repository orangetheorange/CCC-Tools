import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Interactive whiteboard: shows what the tutor draws and lets the student draw with a pen.
struct WhiteboardView: View {
    @Bindable var board: Whiteboard
    @State private var tool: Tool = .pen
    @State private var penColor: Color = .white
    @State private var current: [CGPoint] = []
    @State private var confirmClear = false

    enum Tool { case pen, eraser }
    private let palette: [Color] = [.white, Theme.coral, Theme.sky, Theme.mint, .yellow]

    var body: some View {
        GeometryReader { geo in
            let t = BoardTransform(size: geo.size)
            ZStack {
                BoardCanvas(board: board, live: current.count > 1 ? Whiteboard.Stroke(points: current, color: penColor, width: 4) : nil)
                    .gesture(drawGesture(t))
                if board.isEmpty && current.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "scribble.variable").font(.largeTitle)
                        Text("Draw here, or ask the tutor to draw something.")
                            .font(.callout)
                    }
                    .foregroundStyle(.white.opacity(0.35))
                    .allowsHitTesting(false)
                }
            }
        }
        .aspectRatio(Whiteboard.size.width / Whiteboard.size.height, contentMode: .fit)
        .overlay(alignment: .topTrailing) { toolbar.padding(10) }
        .confirmationDialog("Clear the whole board?", isPresented: $confirmClear) {
            Button("Clear board", role: .destructive) { board.clearAll() }
        }
    }

    private func drawGesture(_ t: BoardTransform) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                let p = t.toBoard(v.location)
                switch tool {
                case .pen: current.append(p)
                case .eraser: board.erase(near: p, radius: 16)
                }
            }
            .onEnded { _ in
                if tool == .pen, current.count > 1 {
                    board.addStroke(Whiteboard.Stroke(points: current, color: penColor, width: 4))
                } else if tool == .pen, let p = current.first {
                    // A tap makes a dot.
                    board.addStroke(Whiteboard.Stroke(points: [p, CGPoint(x: p.x + 0.5, y: p.y + 0.5)], color: penColor, width: 6))
                }
                current = []
            }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(palette, id: \.self) { c in
                Button { penColor = c; tool = .pen } label: {
                    Circle().fill(c).frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.white, lineWidth: tool == .pen && penColor == c ? 2.5 : 0).padding(-3))
                }
                .buttonStyle(.plain)
                .help("Pen")
            }
            Divider().frame(height: 18)
            Button { tool = .eraser } label: {
                Image(systemName: "eraser.fill").foregroundStyle(tool == .eraser ? Theme.amber : .white)
            }
            .buttonStyle(.plain).help("Eraser (erases your strokes)")
            Button { board.undoStroke() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.plain).help("Undo your last stroke")
            Button { confirmClear = true } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).help("Clear the board")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.black.opacity(0.45), in: .capsule)
    }
}

/// Maps between view points and the board's fixed 1000 × 640 space.
struct BoardTransform {
    let scale: CGFloat
    let offset: CGPoint

    init(size: CGSize) {
        let s = min(size.width / Whiteboard.size.width, size.height / Whiteboard.size.height)
        scale = max(s, 0.0001)
        offset = CGPoint(x: (size.width - Whiteboard.size.width * scale) / 2,
                         y: (size.height - Whiteboard.size.height * scale) / 2)
    }

    func toBoard(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale)
    }
}

/// Draws the board (non-interactive). Also used to make the snapshot sent to the tutor.
struct BoardCanvas: View {
    let board: Whiteboard
    var live: Whiteboard.Stroke? = nil
    var animated = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !animated)) { timeline in
            Canvas { ctx, size in
                let t = BoardTransform(size: size)
                ctx.translateBy(x: t.offset.x, y: t.offset.y)
                ctx.scaleBy(x: t.scale, y: t.scale)
                drawBackground(&ctx)
                for item in board.items {
                    let age = animated ? timeline.date.timeIntervalSince(item.created) : 10
                    let p = min(1, max(0, age / 0.45))
                    var c = ctx
                    c.opacity = p
                    draw(item, progress: p, in: &c)
                }
                for s in board.strokes { drawStroke(s, &ctx) }
                if let live { drawStroke(live, &ctx) }
            }
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.13))
        .environment(\.colorScheme, .dark)
    }

    // MARK: Pieces

    private func drawBackground(_ ctx: inout GraphicsContext) {
        var dots = Path()
        for x in stride(from: 20.0, to: Whiteboard.size.width, by: 40) {
            for y in stride(from: 20.0, to: Whiteboard.size.height, by: 40) {
                dots.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
            }
        }
        ctx.fill(dots, with: .color(.white.opacity(0.07)))
    }

    private func drawStroke(_ s: Whiteboard.Stroke, _ ctx: inout GraphicsContext) {
        guard let first = s.points.first else { return }
        var path = Path()
        path.move(to: first)
        if s.points.count > 2 {
            for i in 1..<s.points.count {
                let mid = CGPoint(x: (s.points[i - 1].x + s.points[i].x) / 2, y: (s.points[i - 1].y + s.points[i].y) / 2)
                path.addQuadCurve(to: mid, control: s.points[i - 1])
            }
            path.addLine(to: s.points.last!)
        } else {
            for p in s.points.dropFirst() { path.addLine(to: p) }
        }
        ctx.stroke(path, with: .color(s.color), style: StrokeStyle(lineWidth: s.width, lineCap: .round, lineJoin: .round))
    }

    private func label(_ text: String, size: CGFloat = 20, weight: Font.Weight = .semibold, color: Color = .white) -> Text {
        Text(text).font(.system(size: size, weight: weight, design: .rounded)).foregroundStyle(color)
    }

    private func draw(_ item: Whiteboard.Item, progress p: Double, in ctx: inout GraphicsContext) {
        let color = item.color
        switch item.kind {
        case .text(let text, let size):
            ctx.draw(label(text, size: size, weight: .medium, color: color), at: item.position, anchor: .topLeading)

        case .box(let r, let l):
            let shape = Path(roundedRect: r, cornerRadius: 10)
            ctx.fill(shape, with: .color((item.fill ?? color).opacity(item.fill == nil ? 0.10 : 0.35)))
            ctx.stroke(shape.trimmedPath(from: 0, to: p), with: .color(color), lineWidth: 2.5)
            if let l { ctx.draw(label(l), at: CGPoint(x: r.midX, y: r.midY)) }

        case .circle(let c, let r, let l):
            let shape = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(shape, with: .color((item.fill ?? color).opacity(item.fill == nil ? 0.15 : 0.45)))
            ctx.stroke(shape.trimmedPath(from: 0, to: p), with: .color(color), lineWidth: 2.5)
            if let l { ctx.draw(label(l), at: c) }

        case .line(let from, let to, let l, let arrow, let dashed):
            guard var a = board.center(of: from), var b = board.center(of: to) else { return }
            a = shrink(a, toward: b, by: radius(of: from))
            b = shrink(b, toward: a, by: radius(of: to))
            let end = CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
            drawArrow(from: a, to: end, color: color, arrow: arrow, dashed: dashed, in: &ctx)
            if let l, p >= 1 { ctx.draw(label(l, size: 17, color: color), at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 14)) }

        case .array(let o, let values, let cell, let l, let indices):
            if let l { ctx.draw(label(l, size: 18, color: color), at: CGPoint(x: o.x, y: o.y - 8), anchor: .bottomLeading) }
            let shown = Int((Double(values.count) * p).rounded(.up))
            for (i, v) in values.prefix(shown).enumerated() {
                let r = CGRect(x: o.x + CGFloat(i) * cell, y: o.y, width: cell, height: cell)
                if let h = item.highlights[i] { ctx.fill(Path(r.insetBy(dx: 1.5, dy: 1.5)), with: .color(h.opacity(0.45))) }
                ctx.stroke(Path(r), with: .color(color.opacity(0.8)), lineWidth: 2)
                ctx.draw(label(v, size: min(22, cell * 0.42)), at: CGPoint(x: r.midX, y: r.midY))
                if indices {
                    ctx.draw(label("\(i)", size: 13, weight: .regular, color: .gray), at: CGPoint(x: r.midX, y: r.maxY + 10))
                }
            }

        case .grid(let o, let rows, let cell):
            let cols = rows.map(\.count).max() ?? 0
            for ci in 0..<cols {
                ctx.draw(label("\(ci)", size: 12, weight: .regular, color: .gray),
                         at: CGPoint(x: o.x + (CGFloat(ci) + 0.5) * cell, y: o.y - 9))
            }
            for ri in rows.indices {
                ctx.draw(label("\(ri)", size: 12, weight: .regular, color: .gray),
                         at: CGPoint(x: o.x - 11, y: o.y + (CGFloat(ri) + 0.5) * cell))
            }
            for (ri, row) in rows.enumerated() where Double(ri) <= Double(rows.count) * p {
                for (ci, v) in row.enumerated() {
                    let r = CGRect(x: o.x + CGFloat(ci) * cell, y: o.y + CGFloat(ri) * cell, width: cell, height: cell)
                    if v == "#" { ctx.fill(Path(r), with: .color(.white.opacity(0.55))) }
                    if let h = item.cellHighlights[Whiteboard.GridCell(r: ri, c: ci)] {
                        ctx.fill(Path(r.insetBy(dx: 1.5, dy: 1.5)), with: .color(h.opacity(0.5)))
                    }
                    ctx.stroke(Path(r), with: .color(color.opacity(0.5)), lineWidth: 1.2)
                    if v != "#" && v != "." && !v.isEmpty {
                        ctx.draw(label(v, size: min(20, cell * 0.45)), at: CGPoint(x: r.midX, y: r.midY))
                    }
                }
            }

        case .graph(let rect, let nodes, let edges, let directed):
            let pos = Whiteboard.graphPositions(rect: rect, count: nodes.count)
            let nr: CGFloat = 24
            for (k, e) in edges.enumerated() {
                guard let i = nodes.firstIndex(of: e.from), let j = nodes.firstIndex(of: e.to) else { continue }
                let a = shrink(pos[i], toward: pos[j], by: nr), b = shrink(pos[j], toward: pos[i], by: nr)
                let ec = item.edgeHighlights[k] ?? color.opacity(0.8)
                let end = CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
                drawArrow(from: a, to: end, color: ec, arrow: directed, dashed: false,
                          width: item.edgeHighlights[k] == nil ? 2.2 : 4, in: &ctx)
                if let w = e.label, p >= 1 {
                    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    let bg = Path(roundedRect: CGRect(x: mid.x - 14, y: mid.y - 11, width: 28, height: 22), cornerRadius: 6)
                    ctx.fill(bg, with: .color(Color(red: 0.09, green: 0.10, blue: 0.13)))
                    ctx.draw(label(w, size: 15, color: .orange), at: mid)
                }
            }
            for (i, n) in nodes.enumerated() {
                let c = pos[i]
                let shape = Path(ellipseIn: CGRect(x: c.x - nr, y: c.y - nr, width: 2 * nr, height: 2 * nr))
                let h = item.highlights[i]
                ctx.fill(shape, with: .color((h ?? item.fill ?? color).opacity(h == nil ? 0.18 : 0.6)))
                ctx.stroke(shape, with: .color(h ?? color), lineWidth: 2.5)
                ctx.draw(label(n, size: 18), at: c)
            }
        }
    }

    private func radius(of anchor: Whiteboard.Anchor) -> CGFloat {
        guard case .item(let name) = anchor else { return 0 }
        if let item = board.items.first(where: { $0.id == name }) {
            switch item.kind {
            case .circle(_, let r, _): return r
            case .box(let rect, _): return min(rect.width, rect.height) / 2
            default: return 6
            }
        }
        return 24   // a graph node
    }

    private func shrink(_ a: CGPoint, toward b: CGPoint, by d: CGFloat) -> CGPoint {
        let len = hypot(b.x - a.x, b.y - a.y)
        guard len > d * 2, d > 0 else { return a }
        return CGPoint(x: a.x + (b.x - a.x) / len * d, y: a.y + (b.y - a.y) / len * d)
    }

    private func drawArrow(from a: CGPoint, to b: CGPoint, color: Color, arrow: Bool, dashed: Bool,
                           width: CGFloat = 2.5, in ctx: inout GraphicsContext) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dashed ? [8, 6] : []))
        guard arrow, hypot(b.x - a.x, b.y - a.y) > 4 else { return }
        let ang = atan2(b.y - a.y, b.x - a.x)
        let len: CGFloat = 13
        var head = Path()
        head.move(to: b)
        head.addLine(to: CGPoint(x: b.x - len * cos(ang - 0.45), y: b.y - len * sin(ang - 0.45)))
        head.addLine(to: CGPoint(x: b.x - len * cos(ang + 0.45), y: b.y - len * sin(ang + 0.45)))
        head.closeSubpath()
        ctx.fill(head, with: .color(color))
    }
}

extension Whiteboard {
    /// PNG of the whole board, for sending to the tutor.
    func snapshotPNG() -> Data? {
        let renderer = ImageRenderer(content: BoardCanvas(board: self, animated: false)
            .frame(width: Self.size.width, height: Self.size.height))
        renderer.scale = 1
        guard let cg = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
