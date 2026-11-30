import SwiftUI
import UIKit

/// Renders native glass shapes while UIKit retains every touch, label, and accessible key.
final class HexGlassRendererView: UIView {
    private var content: (UIView & UIContentView)?
    private var items: [HexGlassItem] = []
    private var pressed: Set<Int> = []
    private var surfaces: [HexGlassSurface] = []
    var highlightExposure = 1.0 {
        didSet { if oldValue != highlightExposure { render() } }
    }
    private var renderedSize = CGSize.zero
    private var renderedSlots: Set<Int> = []
    private var compressionDuration = 0.16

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
        guard visible != pressed else { return }
        compressionDuration = visible.isEmpty ? 0.16 : 0.08
        pressed = visible
        render()
    }

    private func render() {
        guard renderedSize.width > 0, renderedSize.height > 0 else { return }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        layer.preferredDynamicRange = lowPower ? .constrainedHigh : .high
        let hdr = !lowPower && (window?.screen.currentEDRHeadroom ?? 1) > 1
            && (window?.screen.potentialEDRHeadroom ?? 1) > 1
        let canvas = HexGlassCanvas(items: items, pressed: pressed,
                                    size: renderedSize, accent: Color(uiColor: tintColor),
                                    exposure: highlightExposure, hdr: hdr,
                                    compressionDuration: compressionDuration)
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
    let pressed: Set<Int>
    let size: CGSize
    let accent: Color
    let exposure: Double
    let hdr: Bool
    let compressionDuration: Double

    var body: some View {
        let compression = reduceMotion || pressed.isEmpty ? 0.0 : 1.0
        let compressionScale = 1 - 0.025 * CGFloat(compression)
        ZStack {
            Color.clear
                .frame(width: size.width, height: size.height)
                .glassEffect(.regular, in: CompositeHexGlassFootprint(items: items, pressed: pressed,
                                                                       compression: compression, reduceMotion: reduceMotion,
                                                                       size: size))
            ForEach(items) { item in
                if pressed.contains(item.id) {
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
                    .scaleEffect(reduceMotion ? 1 : compressionScale)
                    .position(x: item.frame.midX, y: item.frame.midY)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : .easeOut(duration: compressionDuration), value: pressed)
    }
}

private struct CompositeHexGlassFootprint: Shape {
    let items: [HexGlassItem]
    let pressed: Set<Int>
    var compression: Double
    let reduceMotion: Bool
    let size: CGSize

    var animatableData: Double {
        get { compression }
        set { compression = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let composite = CGMutablePath()
        let amount = max(0, min(1, compression))
        for item in items {
            guard pressed.contains(item.id), !reduceMotion else {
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
