// EQGraph (docs/02 mục 4.14): đồ thị EQ 10 dải vẽ bằng Canvas, kéo trực tiếp.
// - Kéo dọc một điểm dải: đổi dB theo Δy (bước 0,5, kẹp −18…+6); chạm đúp: về 0 dB.
// - Kéo ngang tay nắm "cắt trầm" / "cắt chói" ở đáy đồ thị theo thang log.
// - Khi kéo, đồ thị vẽ theo giá trị tạm `dragEQ` (mượt 60 khung hình); AppModel chỉ nhận tối đa 30 lần mỗi giây
//   và một lần cuối khi thả tay. Khung nhỏ (`isMini`) chỉ đọc, dùng ở chế độ Đơn giản.

import SwiftUI
import NoizeCore

struct EQGraph: View {
    /// EQ hiện tại của mix.
    var eq: EQSettings
    /// 64 cột phổ, dB −90…0; rỗng thì không vẽ cột.
    var spectrum: [Float] = []
    /// Khung nhỏ chỉ đọc: không nhãn, không phổ, không cử chỉ, không có thẻ kính riêng (đặt trong GlassCard của nơi dùng).
    var isMini = false
    @Binding var selectedBand: Int?
    /// Gọi khi người dùng đổi một giá trị (đã giới hạn tần suất khi kéo).
    var onEdit: (EQEdit) -> Void = { _ in }

    @State private var dragEQ: EQSettings?
    @State private var lastEdit: EQEdit?
    @State private var session: DragSession?
    @State private var lastBucket: Int?
    @State private var lastTap: (band: Int, time: Date)?
    @State private var throttle = UpdateThrottle(perSecond: 30)

    private enum Target: Equatable {
        case band(Int)
        case lowCut
        case highCut
        case empty
    }

    private struct DragSession {
        var target: Target
        var startDB: Double
        var handleOffset: CGFloat
        var didMove = false
    }

    private var displayEQ: EQSettings { dragEQ ?? eq }
    private var frameHeight: CGFloat {
        EQGraphGeometry.frameHeight(isMini: isMini, isCompactHeight: NoizeSize.isCompactHeight)
    }

    // MARK: Màu riêng của đồ thị (sáng/tối)

    private static let gridZero = Color(dark: "#FFFFFF29", light: "#1C203333")
    private static let gridDash = Color(dark: "#FFFFFF0F", light: "#1C203317")
    private static let bandLine = Color(dark: "#FFFFFF0A", light: "#1C20330F")
    private static let curveStroke = Color(dark: "#B4BDFF", light: "#4F5BD5")
    private static let handleFill = Color(dark: "#0E2A33", light: "#DDF5F1")
    private static let bandLabels = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private static let dbLabels: [(Double, String)] = [(6, "+6"), (0, "0"), (-6, "\u{2212}6"), (-12, "\u{2212}12"), (-18, "\u{2212}18")]

    // MARK: Body

    var body: some View {
        if isMini {
            canvasView.allowsHitTesting(false)
        } else {
            GlassCard(padding: 0) { canvasView }
        }
    }

    private var canvasView: some View {
        GeometryReader { proxy in
            let geometry = EQGraphGeometry.make(isMini: isMini, isCompactHeight: NoizeSize.isCompactHeight, width: proxy.size.width)
            Canvas { context, size in
                draw(in: context, size: size, geometry: geometry)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(geometry: geometry), including: isMini ? .none : .all)
            .accessibilityChildren { accessibilityElements(geometry: geometry) }
        }
        .frame(height: frameHeight)
    }

    // MARK: Vẽ

    private func draw(in context: GraphicsContext, size: CGSize, geometry g: EQGraphGeometry) {
        let plot = g.plot
        let eq = displayEQ

        if isMini {
            strokeLine(context, from: CGPoint(x: plot.minX, y: g.y(forDB: 0)), to: CGPoint(x: plot.maxX, y: g.y(forDB: 0)),
                       color: Self.gridZero, width: 1)
        } else {
            drawGrid(context, geometry: g)
            drawSpectrum(context, geometry: g)
        }
        drawResponse(context, geometry: g, eq: eq)
        drawCuts(context, geometry: g, eq: eq)
        guard !isMini else { return }
        drawPoints(context, geometry: g, eq: eq, size: size)
        drawCutHandles(context, geometry: g, eq: eq)
    }

    private func strokeLine(_ context: GraphicsContext, from: CGPoint, to: CGPoint, color: Color, width: CGFloat, dash: [CGFloat] = []) {
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
    }

    private func drawGrid(_ context: GraphicsContext, geometry g: EQGraphGeometry) {
        let plot = g.plot
        for (db, label) in Self.dbLabels {
            let y = g.y(forDB: db)
            if db == 0 {
                strokeLine(context, from: CGPoint(x: plot.minX, y: y), to: CGPoint(x: plot.maxX, y: y), color: Self.gridZero, width: 1)
            } else {
                strokeLine(context, from: CGPoint(x: plot.minX, y: y), to: CGPoint(x: plot.maxX, y: y),
                           color: Self.gridDash, width: 1, dash: [2, 4])
            }
            context.draw(Text(label).font(.system(size: 10.5)).foregroundColor(NoizeColor.textSecondary),
                         at: CGPoint(x: plot.minX - 8, y: y), anchor: .trailing)
        }
        for (index, frequency) in EQSettings.bandFrequencies.enumerated() {
            let x = g.x(forHz: frequency)
            strokeLine(context, from: CGPoint(x: x, y: plot.minY), to: CGPoint(x: x, y: plot.maxY), color: Self.bandLine, width: 1)
            context.draw(Text(Self.bandLabels[index]).font(.system(size: 10.5)).foregroundColor(NoizeColor.textSecondary),
                         at: CGPoint(x: x, y: plot.maxY + 11), anchor: .center)
        }
    }

    private func drawSpectrum(_ context: GraphicsContext, geometry g: EQGraphGeometry) {
        let count = spectrum.count
        guard count > 0 else { return }
        let plot = g.plot
        let barWidth = min(3.4, plot.width / CGFloat(count) * 0.75)
        var bars = Path()
        for (index, value) in spectrum.enumerated() {
            let fraction = count > 1 ? CGFloat(index) / CGFloat(count - 1) : 0.5
            let level = CGFloat(min(1, max(0, (Double(value) + 90) / 90)))
            let height = level * plot.height
            guard height > 0.5 else { continue }
            let rect = CGRect(x: plot.minX + plot.width * fraction - barWidth / 2, y: plot.maxY - height, width: barWidth, height: height)
            bars.addRoundedRect(in: rect, cornerSize: CGSize(width: 1.2, height: 1.2))
        }
        let gradient = Gradient(colors: [NoizeColor.playing.opacity(0.34), NoizeColor.playing.opacity(0.04)])
        context.fill(bars, with: .linearGradient(gradient, startPoint: CGPoint(x: plot.midX, y: plot.minY),
                                                 endPoint: CGPoint(x: plot.midX, y: plot.maxY)))
    }

    private func drawResponse(_ context: GraphicsContext, geometry g: EQGraphGeometry, eq: EQSettings) {
        let plot = g.plot
        let values = EQResponse.curve(eq: eq, points: 160)
        guard values.count > 1 else { return }
        var line = Path()
        for (index, db) in values.enumerated() {
            let point = CGPoint(x: plot.minX + plot.width * CGFloat(index) / CGFloat(values.count - 1),
                                y: g.y(forDB: min(6, max(-22, db))))
            if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
        }
        var area = line
        area.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        area.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        area.closeSubpath()

        context.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: plot.minX, y: plot.minY - 4, width: plot.width, height: plot.height + 4)))
            layer.fill(area, with: .linearGradient(Gradient(colors: [NoizeColor.accent.opacity(0.30), NoizeColor.accent.opacity(0)]),
                                                   startPoint: CGPoint(x: plot.midX, y: plot.minY),
                                                   endPoint: CGPoint(x: plot.midX, y: plot.maxY)))
            layer.stroke(line, with: .color(NoizeColor.accent.opacity(0.18)),
                         style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            layer.stroke(line, with: .color(Self.curveStroke),
                         style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawCuts(_ context: GraphicsContext, geometry g: EQGraphGeometry, eq: EQSettings) {
        let plot = g.plot
        if eq.lowCutHz > 20.5 {
            let x = g.x(forHz: eq.lowCutHz)
            context.fill(Path(CGRect(x: plot.minX, y: plot.minY, width: x - plot.minX, height: plot.height)), with: .color(NoizeColor.scrim))
            strokeLine(context, from: CGPoint(x: x, y: plot.minY), to: CGPoint(x: x, y: plot.maxY),
                       color: NoizeColor.playing.opacity(0.7), width: 1, dash: [3, 3])
        }
        if eq.highCutHz < 19_999.5 {
            let x = g.x(forHz: eq.highCutHz)
            context.fill(Path(CGRect(x: x, y: plot.minY, width: plot.maxX - x, height: plot.height)), with: .color(NoizeColor.scrim))
            strokeLine(context, from: CGPoint(x: x, y: plot.minY), to: CGPoint(x: x, y: plot.maxY),
                       color: NoizeColor.playing.opacity(0.7), width: 1, dash: [3, 3])
        }
    }

    /// Tâm tay nắm cắt, giữ trong vùng vẽ để capsule không tràn ra ngoài.
    private func handleCenterX(_ hz: Double, geometry g: EQGraphGeometry) -> CGFloat {
        min(g.plot.maxX - 25, max(g.plot.minX + 25, g.x(forHz: hz)))
    }

    private func drawCutHandles(_ context: GraphicsContext, geometry g: EQGraphGeometry, eq: EQSettings) {
        let top = g.plot.maxY - 6 - 20
        for (hz, text) in [(eq.lowCutHz, NoizeFormat.lowCut(eq.lowCutHz)), (eq.highCutHz, NoizeFormat.highCut(eq.highCutHz))] {
            let centerX = handleCenterX(hz, geometry: g)
            let rect = CGRect(x: centerX - 25, y: top, width: 50, height: 20)
            let capsule = Path(roundedRect: rect, cornerRadius: 10)
            context.fill(capsule, with: .color(Self.handleFill))
            context.stroke(capsule, with: .color(NoizeColor.playing), lineWidth: 1)
            context.draw(Text(text).font(.system(size: 10.5, weight: .bold)).foregroundColor(NoizeColor.playing),
                         at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    private func drawPoints(_ context: GraphicsContext, geometry g: EQGraphGeometry, eq: EQSettings, size: CGSize) {
        let lowX = eq.lowCutHz > 20.5 ? g.x(forHz: eq.lowCutHz) : -CGFloat.infinity
        let highX = eq.highCutHz < 19_999.5 ? g.x(forHz: eq.highCutHz) : CGFloat.infinity
        var selectedPoint: (CGPoint, Int)?

        for (index, frequency) in EQSettings.bandFrequencies.enumerated() where eq.bands.indices.contains(index) {
            let center = CGPoint(x: g.x(forHz: frequency), y: g.y(forDB: eq.bands[index]))
            let isSelected = selectedBand == index
            let isCut = center.x < lowX || center.x > highX
            context.drawLayer { layer in
                layer.opacity = isCut ? 0.35 : 1
                if isSelected {
                    layer.fill(Path(ellipseIn: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)),
                               with: .color(NoizeColor.accent.opacity(0.22)))
                    let dot = Path(ellipseIn: CGRect(x: center.x - 7.5, y: center.y - 7.5, width: 15, height: 15))
                    layer.fill(dot, with: .color(NoizeColor.accent))
                    layer.stroke(dot, with: .color(.white), lineWidth: 2)
                } else {
                    let dot = Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
                    layer.fill(dot, with: .color(NoizeColor.surfaceDot))
                    layer.stroke(dot, with: .color(Self.curveStroke), lineWidth: 2)
                }
            }
            if isSelected { selectedPoint = (center, index) }
        }

        if let (center, index) = selectedPoint {
            let text = "\(NoizeFormat.hz(EQSettings.bandFrequencies[index])) · \(NoizeFormat.db(eq.bands[index]))"
            let width = max(92, CGFloat(text.count) * 7 + 18)
            var top = center.y - 14 - 24
            if top < 2 { top = center.y + 14 }
            let left = min(size.width - 4 - width, max(4, center.x - width / 2))
            let rect = CGRect(x: left, y: top, width: width, height: 24)
            context.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(NoizeColor.chipSelectedBg))
            context.draw(Text(text).font(.system(size: 12, weight: .bold)).foregroundColor(NoizeColor.chipSelectedText),
                         at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    // MARK: Cử chỉ

    private func dragGesture(geometry g: EQGraphGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if session == nil { begin(at: value.startLocation, geometry: g) }
                update(value, geometry: g)
            }
            .onEnded { value in
                finish(value, geometry: g)
            }
    }

    private func target(at point: CGPoint, geometry g: EQGraphGeometry, eq: EQSettings) -> (Target, CGFloat) {
        let plot = g.plot
        // Tay nắm cắt ưu tiên khi chạm trong 30 pt cuối vùng vẽ.
        if point.y >= plot.maxY - 30 && point.y <= plot.maxY + 20 {
            let lowX = handleCenterX(eq.lowCutHz, geometry: g)
            let highX = handleCenterX(eq.highCutHz, geometry: g)
            let lowDistance = abs(point.x - lowX)
            let highDistance = abs(point.x - highX)
            if min(lowDistance, highDistance) <= 28 {
                return lowDistance <= highDistance ? (.lowCut, lowX - point.x) : (.highCut, highX - point.x)
            }
        }
        var bestIndex: Int?
        var bestDistance = CGFloat.infinity
        for (index, frequency) in EQSettings.bandFrequencies.enumerated() {
            let distance = abs(point.x - g.x(forHz: frequency))
            if distance <= 22, distance < bestDistance {
                bestIndex = index
                bestDistance = distance
            }
        }
        if let bestIndex { return (.band(bestIndex), 0) }
        return (.empty, 0)
    }

    private func begin(at point: CGPoint, geometry g: EQGraphGeometry) {
        let current = displayEQ
        let (found, offset) = target(at: point, geometry: g, eq: current)
        var startDB = 0.0
        if case .band(let index) = found {
            startDB = current.bands[index]
            selectedBand = index
        }
        session = DragSession(target: found, startDB: startDB, handleOffset: offset)
        lastBucket = Int(startDB.rounded(.down))
        NoizeHaptics.prepare()
    }

    private func update(_ value: DragGesture.Value, geometry g: EQGraphGeometry) {
        guard var current = session else { return }
        let travel = hypot(value.translation.width, value.translation.height)
        if !current.didMove, travel > 4 {
            current.didMove = true
            session = current
            if current.target != .empty { NoizeHaptics.press() }
        }
        guard current.didMove else { return }

        switch current.target {
        case .band(let index):
            var db = current.startDB + g.db(forDeltaY: value.translation.height)
            db = (db * 2).rounded() / 2
            db = min(EQSettings.gainRange.upperBound, max(EQSettings.gainRange.lowerBound, db))
            let bucket = Int(db.rounded(.down))
            if bucket != lastBucket {
                lastBucket = bucket
                NoizeHaptics.select()
            }
            apply(.band(index: index, db: db))
        case .lowCut:
            apply(.lowCut(roundedHz(g.hz(forX: value.location.x + current.handleOffset))))
        case .highCut:
            apply(.highCut(roundedHz(g.hz(forX: value.location.x + current.handleOffset))))
        case .empty:
            break
        }
    }

    private func finish(_ value: DragGesture.Value, geometry g: EQGraphGeometry) {
        defer {
            session = nil
            lastBucket = nil
        }
        guard let current = session else { return }
        if current.didMove {
            throttle.flush()
            if let lastEdit { onEdit(lastEdit) }
            lastEdit = nil
            dragEQ = nil
            return
        }
        // Chạm không kéo.
        switch current.target {
        case .band(let index):
            let now = Date()
            if let previous = lastTap, previous.band == index, now.timeIntervalSince(previous.time) < 0.4 {
                lastTap = nil
                NoizeHaptics.tap()
                onEdit(.band(index: index, db: 0))
            } else {
                lastTap = (index, now)
            }
        case .empty:
            selectedBand = nil
        case .lowCut, .highCut:
            break
        }
    }

    /// Đổi giá trị tạm để vẽ ngay, và gửi lên AppModel có giới hạn tần suất.
    private func apply(_ edit: EQEdit) {
        let updated = displayEQ.applying(edit)
        guard updated != dragEQ else { return }
        dragEQ = updated
        lastEdit = edit
        throttle.submit { onEdit(edit) }
    }

    private func roundedHz(_ hz: Double) -> Double {
        hz < 1_000 ? hz.rounded() : (hz / 10).rounded() * 10
    }

    // MARK: VoiceOver

    /// QA-006: mỗi phần tử trợ năng nằm đúng chỗ điểm vẽ (cột dọc quanh tần số dải), không xếp thành một cột.
    @ViewBuilder
    private func accessibilityElements(geometry: EQGraphGeometry) -> some View {
        if !isMini {
            ZStack(alignment: .topLeading) {
                ForEach(EQSettings.bandFrequencies.indices, id: \.self) { index in
                    let frequency = EQSettings.bandFrequencies[index]
                    Color.clear
                        .frame(width: 24, height: geometry.plot.height)
                        .accessibilityElement()
                        .accessibilityLabel("Dải \(NoizeFormat.hz(frequency))")
                        .accessibilityValue(NoizeFormat.db(eq.bands[index]))
                        .accessibilityIdentifier("eq.band.\(index)")
                        .accessibilityAdjustableAction { direction in
                            selectedBand = index
                            let step = direction == .increment ? 0.5 : -0.5
                            onEdit(.band(index: index, db: eq.bands[index] + step))
                        }
                        .offset(x: geometry.x(forHz: frequency) - 12, y: geometry.plot.minY)
                }
                Color.clear
                    .frame(width: 28, height: 28)
                    .accessibilityElement()
                    .accessibilityLabel("Cắt trầm")
                    .accessibilityValue(NoizeFormat.lowCut(eq.lowCutHz))
                    .accessibilityIdentifier("eq.lowCut")
                    .accessibilityAdjustableAction { direction in
                        onEdit(.lowCut(sixthOctave(eq.lowCutHz, up: direction == .increment)))
                    }
                    .offset(x: geometry.x(forHz: eq.lowCutHz) - 14, y: 4)
                Color.clear
                    .frame(width: 28, height: 28)
                    .accessibilityElement()
                    .accessibilityLabel("Cắt chói")
                    .accessibilityValue(NoizeFormat.highCut(eq.highCutHz))
                    .accessibilityIdentifier("eq.highCut")
                    .accessibilityAdjustableAction { direction in
                        onEdit(.highCut(sixthOctave(eq.highCutHz, up: direction == .increment)))
                    }
                    .offset(x: geometry.x(forHz: eq.highCutHz) - 14, y: 4)
            }
        }
    }

    private func sixthOctave(_ hz: Double, up: Bool) -> Double {
        let ratio = pow(2.0, 1.0 / 6.0)
        return roundedHz(up ? hz * ratio : hz / ratio)
    }
}

struct EQGraph_Previews: PreviewProvider {
    private struct Demo: View {
        @State var eq: EQSettings
        @State var selected: Int? = 2
        var body: some View {
            VStack(spacing: 16) {
                EQGraph(eq: eq, spectrum: (0..<64).map { -30 - Float($0) * 0.35 }, selectedBand: $selected) { edit in
                    eq = eq.applying(edit)
                }
                EQGraph(eq: eq, isMini: true, selectedBand: .constant(nil))
            }
            .padding(20)
            .background(AppBackground())
        }
    }

    static var previews: some View {
        Group {
            Demo(eq: EQPresets.all[3].settings).preferredColorScheme(.dark)
            Demo(eq: EQPresets.all[3].settings).preferredColorScheme(.light)
        }
    }
}
