import SwiftUI
import UIKit

/// Renders native glass shapes while UIKit retains every touch, label, and accessible key.
final class HexGlassRendererView: UIView {
    private var content: (UIView & UIContentView)?
    private var items: [HexGlassItem] = []
    private var compressionValues: [Int: Double] = [:]
    private var compressionTargets: [Int: Double] = [:]
    private var compressionDriver: CADisplayLink?
    private var lastCompressionTimestamp: CFTimeInterval = 0
    private var surfaces: [HexGlassSurface] = []
    var highlightExposure = 1.0 {
        didSet { if oldValue != highlightExposure { render() } }
    }
    private var renderedSize = CGSize.zero
    private var renderedSlots: Set<Int> = []

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: HexGlassRendererView, _: UITraitCollection) in
            view.render()
        }
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func update(geometry: HexGeometry) {
        let surfaces = geometry.placedKeys.enumerated().map { index, placed in
            HexGlassSurface(id: index, polygon: placed.polygon, stroke: geometry.stroke)
        }
        update(surfaces: surfaces, size: CGSize(width: geometry.width, height: geometry.height))
    }

    func update(surfaces: [HexGlassSurface], size: CGSize) {
        content?.frame = bounds
        guard size != renderedSize || surfaces != self.surfaces else { return }
        renderedSize = size
        renderedSlots = Set(surfaces.map(\.id))
        self.surfaces = surfaces
        items = surfaces.map { surface in
            let polygon = UIBezierPath()
            for (index, point) in surface.polygon.enumerated() {
                let position = CGPoint(x: point.x, y: point.y)
                if index == 0 { polygon.move(to: position) } else { polygon.addLine(to: position) }
            }
            polygon.close()
            let stroke = CGFloat(surface.stroke)
            let frame = polygon.bounds.insetBy(dx: -stroke / 2, dy: -stroke / 2)
            polygon.apply(CGAffineTransform(translationX: -frame.minX, y: -frame.minY))
            let border = polygon.cgPath.copy(strokingWithWidth: stroke, lineCap: .round,
                                             lineJoin: .round, miterLimit: 10)
            let footprint = polygon.cgPath.union(border)
            var backToCanvas = CGAffineTransform(translationX: frame.minX, y: frame.minY)
            let canvasFootprint = footprint.copy(using: &backToCanvas) ?? footprint
            return HexGlassItem(id: surface.id, frame: frame,
                                footprint: footprint, canvasFootprint: canvasFootprint)
        }
        render()
    }

    func setFeedback(pressed slots: Set<Int>) {
        let visible = slots.intersection(renderedSlots)
        let currentlyPressed = Set(compressionTargets.filter { $0.value == 1 }.map(\.key))
        guard visible != currentlyPressed else { return }
        for id in visible {
            compressionTargets[id] = 1
            compressionValues[id] = compressionValues[id] ?? 0
        }
        for (id, target) in compressionTargets where target == 1 && !visible.contains(id) {
            compressionTargets[id] = 0
        }
        if UIAccessibility.isReduceMotionEnabled {
            compressionTargets = compressionTargets.filter { $0.value == 1 }
            compressionValues = compressionTargets.mapValues { _ in 1 }
            compressionDriver?.invalidate()
            compressionDriver = nil
        } else {
            startCompressionDriverIfNeeded()
        }
        render()
    }

    private func startCompressionDriverIfNeeded() {
        guard compressionDriver == nil, !compressionTargets.isEmpty else { return }
        lastCompressionTimestamp = 0
        let driver = CADisplayLink(target: self, selector: #selector(advanceCompression(_:)))
        driver.add(to: .main, forMode: .common)
        compressionDriver = driver
    }

    @objc private func advanceCompression(_ driver: CADisplayLink) {
        let delta = lastCompressionTimestamp == 0 ? driver.duration : driver.timestamp - lastCompressionTimestamp
        lastCompressionTimestamp = driver.timestamp
        var completed: [Int] = []
        for (id, target) in compressionTargets {
            let current = compressionValues[id] ?? 0
            let rate = delta / (target == 1 ? 0.08 : 0.16)
            let next = target == 1 ? min(1, current + rate) : max(0, current - rate)
            compressionValues[id] = next
            if target == 0 && next == 0 { completed.append(id) }
        }
        for id in completed {
            compressionValues.removeValue(forKey: id)
            compressionTargets.removeValue(forKey: id)
        }
        let settled = compressionTargets.allSatisfy { compressionValues[$0.key] == $0.value }
        if settled {
            driver.invalidate()
            compressionDriver = nil
        }
        render()
    }

    private func render() {
        guard renderedSize.width > 0, renderedSize.height > 0 else { return }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        layer.preferredDynamicRange = lowPower ? .constrainedHigh : .high
        let hdr = !lowPower && (window?.screen.currentEDRHeadroom ?? 1) > 1
            && (window?.screen.potentialEDRHeadroom ?? 1) > 1
        let canvas = HexGlassCanvas(items: items,
                                    size: renderedSize, accent: Color(uiColor: tintColor),
                                    exposure: highlightExposure, hdr: hdr,
                                    compression: compressionValues)
        let configuration = UIHostingConfiguration { canvas }
            .margins(.all, 0).minSize(width: 0, height: 0)
        if let content {
            content.configuration = configuration
        } else {
            let view = configuration.makeContentView()
            view.backgroundColor = .clear
            view.isOpaque = false
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            addSubview(view)
            content = view
        }
        content?.frame = bounds
        content?.layer.preferredDynamicRange = lowPower ? .constrainedHigh : .high
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        render()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        render()
    }
}

struct HexGlassSurface: Equatable {
    let id: Int
    let polygon: [HexPoint]
    let stroke: Double
}

private struct HexGlassItem: Identifiable {
    let id: Int
    let frame: CGRect
    let footprint: CGPath
    let canvasFootprint: CGPath
}

private struct HexGlassCanvas: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let items: [HexGlassItem]
    let size: CGSize
    let accent: Color
    let exposure: Double
    let hdr: Bool
    let compression: [Int: Double]

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: size.width, height: size.height)
                .glassEffect(.regular, in: CompositeHexGlassFootprint(items: items, compression: compression,
                                                                       reduceMotion: reduceMotion, size: size))
            ForEach(items) { item in
                if compression[item.id] != nil {
                    let shape = HexGlassFootprint(outline: item.footprint, size: item.frame.size)
                    ZStack {
                        shape.fill(colorScheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.14))
                        if colorScheme == .dark && hdr {
                            shape.fill(Color(uiColor: UIColor(red: 1, green: 1, blue: 1, alpha: 0.16,
                                                               linearExposure: CGFloat(pow(2, exposure)))))
                        }
                        shape.stroke(accent.opacity(0.8), lineWidth: 2)
                    }
                    .frame(width: item.frame.width, height: item.frame.height)
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.025 * CGFloat(compression[item.id] ?? 0))
                    .position(x: item.frame.midX, y: item.frame.midY)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CompositeHexGlassFootprint: Shape {
    let items: [HexGlassItem]
    let compression: [Int: Double]
    let reduceMotion: Bool
    let size: CGSize

    func path(in rect: CGRect) -> Path {
        let composite = CGMutablePath()
        for item in items {
            let amount = reduceMotion ? 0 : max(0, min(1, compression[item.id] ?? 0))
            guard amount > 0 else {
                composite.addPath(item.canvasFootprint)
                continue
            }
            let scale = CGFloat(1 - 0.025 * amount)
            var transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                              tx: (1 - scale) * item.frame.midX,
                                              ty: (1 - scale) * item.frame.midY)
            if let compressed = item.canvasFootprint.copy(using: &transform) {
                composite.addPath(compressed)
            }
        }
        let fit = CGAffineTransform(a: rect.width / size.width, b: 0, c: 0,
                                    d: rect.height / size.height, tx: rect.minX, ty: rect.minY)
        return Path(composite).applying(fit)
    }
}

private struct HexGlassFootprint: Shape {
    let outline: CGPath
    let size: CGSize

    func path(in rect: CGRect) -> Path {
        let transform = CGAffineTransform(a: rect.width / size.width, b: 0, c: 0,
                                          d: rect.height / size.height, tx: rect.minX, ty: rect.minY)
        return Path(outline).applying(transform)
    }
}
