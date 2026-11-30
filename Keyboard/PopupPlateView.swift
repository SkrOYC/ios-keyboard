import UIKit

final class PopupPlateView: UIView {
    private var cells: [UILabel] = []
    private var plate = UIBezierPath()
    private var renderedPopup: PopupModel?
    private var renderedSelection: Int?
    private var hasRenderedSelection = false
    private(set) var plateBounds = CGRect.zero

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PopupPlateView, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    static func frame(for popup: PopupModel) -> CGRect {
        var bounds = popup.entries.reduce(CGRect.null) { result, entry in
            result.union(CGRect(x: entry.rect.x, y: entry.rect.y, width: entry.rect.width, height: entry.rect.height))
        }
        guard !bounds.isNull else { return .zero }
        bounds = bounds.union(CGRect(x: popup.stemAnchor.x - 1, y: popup.stemAnchor.y - 1, width: 2, height: 2))
        return bounds.insetBy(dx: -10, dy: -10)
    }

    func update(popup: PopupModel, selected: Int?) {
        let structureChanged = popup != renderedPopup
        if structureChanged {
            renderedPopup = popup
            updateStructure(popup)
        }
        guard structureChanged || !hasRenderedSelection || renderedSelection != selected else { return }
        renderedSelection = selected
        hasRenderedSelection = true
        for (index, label) in cells.enumerated() {
            let isSelected = selected == index
            label.transform = .identity
            label.backgroundColor = isSelected ? tintColor.withAlphaComponent(0.25) : .clear
            label.layer.borderWidth = isSelected ? 2 : 0
            label.layer.borderColor = tintColor.cgColor
            label.transform = isSelected && !UIAccessibility.isReduceMotionEnabled
                ? CGAffineTransform(scaleX: 1.025, y: 1.025) : .identity
        }
    }

    private func updateStructure(_ popup: PopupModel) {
        while cells.count > popup.entries.count { cells.removeLast().removeFromSuperview() }
        while cells.count < popup.entries.count {
            let label = UILabel()
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.45
            label.isAccessibilityElement = false
            label.layer.masksToBounds = true
            addSubview(label)
            cells.append(label)
        }
        plateBounds = popup.entries.reduce(CGRect.null) { result, entry in
            result.union(CGRect(x: entry.rect.x, y: entry.rect.y, width: entry.rect.width, height: entry.rect.height))
        }
        guard !plateBounds.isNull else {
            plate = UIBezierPath()
            setNeedsDisplay()
            return
        }
        let radius = min(12, popup.cellWidth * 0.12)
        let localPlateBounds = plateBounds.offsetBy(dx: -frame.minX, dy: -frame.minY)
        plate = UIBezierPath(roundedRect: localPlateBounds, cornerRadius: radius)
        if let nearest = popup.entries.first {
            let stem = UIBezierPath()
            stem.move(to: CGPoint(x: nearest.center.x - radius - Double(frame.minX), y: localPlateBounds.maxY - 1))
            stem.addLine(to: CGPoint(x: popup.stemAnchor.x - Double(frame.minX), y: popup.stemAnchor.y - Double(frame.minY)))
            stem.addLine(to: CGPoint(x: nearest.center.x + radius - Double(frame.minX), y: localPlateBounds.maxY - 1))
            stem.close()
            plate.append(stem)
        }
        for (index, entry) in popup.entries.enumerated() {
            let label = cells[index]
            label.frame = CGRect(x: entry.rect.x - Double(frame.minX), y: entry.rect.y - Double(frame.minY),
                                 width: entry.rect.width, height: entry.rect.height).insetBy(dx: 2, dy: 2)
            label.text = entry.choice == .capsLock ? "⇪" : entry.choice.label
            label.accessibilityLabel = entry.choice.label
            label.font = .systemFont(ofSize: min(26, popup.cellHeight * 0.45), weight: .medium)
            label.textColor = .label
            label.layer.cornerRadius = radius
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        UIColor.secondarySystemBackground.setFill()
        plate.fill()
        UIColor.separator.setStroke()
        plate.lineWidth = 1
        plate.stroke()
    }
}
