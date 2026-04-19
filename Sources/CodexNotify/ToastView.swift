import AppKit
import CodexNotifyKit

final class ToastView: NSVisualEffectView {
    static let preferredWidth: CGFloat = 356

    private enum Metrics {
        static let horizontalPadding: CGFloat = 14
        static let verticalPadding: CGFloat = 11
        static let verticalSpacing: CGFloat = 8
        static let phaseHorizontalPadding: CGFloat = 8
        static let phaseVerticalPadding: CGFloat = 3
        static let cornerRadius: CGFloat = 18
        static let borderWidth: CGFloat = 1
        static let glossHeight: CGFloat = 56
    }

    private let titleLabel = NSTextField(labelWithString: "")
    private let snippetLabel = NSTextField(wrappingLabelWithString: "")
    private let phaseLabel = NSTextField(labelWithString: "")
    private let phaseBackgroundView = NSView(frame: .zero)
    private let glossHighlightView = GlossHighlightView(frame: .zero)
    private let topRow = NSStackView()
    private let rootStack = NSStackView()
    private var trackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet {
            updateSurfaceAppearance()
        }
    }

    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureView()
        configureLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func configure(with payload: ToastPayload) {
        titleLabel.stringValue = payload.title
        phaseLabel.stringValue = payload.phaseLabel ?? ""
        phaseBackgroundView.isHidden = payload.phaseLabel == nil
        snippetLabel.stringValue = payload.snippet
        toolTip = payload.snippet.isEmpty ? payload.title : "\(payload.title)\n\(payload.snippet)"
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func updateTrackingAreas() {
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self
        )
        addTrackingArea(trackingArea)
        self.trackingArea = trackingArea
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
    }

    override func layout() {
        super.layout()
        updateMaskImage()
    }

    private func configureView() {
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Metrics.cornerRadius
        layer?.masksToBounds = true
        layer?.borderWidth = Metrics.borderWidth
        updateSurfaceAppearance()

        widthAnchor.constraint(equalToConstant: Self.preferredWidth).isActive = true

        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        snippetLabel.font = .systemFont(ofSize: 12, weight: .regular)
        snippetLabel.textColor = NSColor.white.withAlphaComponent(0.8)
        snippetLabel.maximumNumberOfLines = 2
        snippetLabel.lineBreakMode = .byTruncatingTail

        phaseBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        phaseBackgroundView.wantsLayer = true
        phaseBackgroundView.layer?.cornerRadius = 999
        phaseBackgroundView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        phaseBackgroundView.setContentHuggingPriority(.required, for: .horizontal)
        phaseBackgroundView.setContentCompressionResistancePriority(.required, for: .horizontal)

        phaseLabel.translatesAutoresizingMaskIntoConstraints = false
        phaseLabel.font = .systemFont(ofSize: 10, weight: .medium)
        phaseLabel.textColor = NSColor.white.withAlphaComponent(0.76)
        phaseBackgroundView.addSubview(phaseLabel)

        glossHighlightView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            phaseLabel.leadingAnchor.constraint(equalTo: phaseBackgroundView.leadingAnchor, constant: Metrics.phaseHorizontalPadding),
            phaseLabel.trailingAnchor.constraint(equalTo: phaseBackgroundView.trailingAnchor, constant: -Metrics.phaseHorizontalPadding),
            phaseLabel.topAnchor.constraint(equalTo: phaseBackgroundView.topAnchor, constant: Metrics.phaseVerticalPadding),
            phaseLabel.bottomAnchor.constraint(equalTo: phaseBackgroundView.bottomAnchor, constant: -Metrics.phaseVerticalPadding),
        ])
    }

    private func configureLayout() {
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.distribution = .fill
        topRow.spacing = 8
        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.addArrangedSubview(titleLabel)
        topRow.addArrangedSubview(phaseBackgroundView)

        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.distribution = .fill
        rootStack.spacing = Metrics.verticalSpacing
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(topRow)
        rootStack.addArrangedSubview(snippetLabel)

        addSubview(glossHighlightView)
        addSubview(rootStack)

        NSLayoutConstraint.activate([
            glossHighlightView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glossHighlightView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glossHighlightView.topAnchor.constraint(equalTo: topAnchor),
            glossHighlightView.heightAnchor.constraint(equalToConstant: Metrics.glossHeight),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.horizontalPadding),
            rootStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.horizontalPadding),
            rootStack.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.verticalPadding),
            rootStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Metrics.verticalPadding),
            snippetLabel.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
        ])
    }

    private func updateSurfaceAppearance() {
        layer?.borderColor = NSColor.white.withAlphaComponent(isHovering ? 0.28 : 0.18).cgColor
        layer?.backgroundColor = NSColor.white.withAlphaComponent(isHovering ? 0.1 : 0.07).cgColor
        glossHighlightView.setHovering(isHovering)
    }

    private func updateMaskImage() {
        guard bounds.width > 0, bounds.height > 0 else {
            maskImage = nil
            return
        }

        let image = NSImage(size: bounds.size)
        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: bounds.size).fill()
        NSColor.white.setFill()
        NSBezierPath(
            roundedRect: NSRect(origin: .zero, size: bounds.size),
            xRadius: Metrics.cornerRadius,
            yRadius: Metrics.cornerRadius
        ).fill()
        image.unlockFocus()
        maskImage = image
    }
}

private final class GlossHighlightView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        updateGradient(isHovering: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        CAGradientLayer()
    }

    func setHovering(_ isHovering: Bool) {
        updateGradient(isHovering: isHovering)
    }

    private func updateGradient(isHovering: Bool) {
        guard let gradientLayer = layer as? CAGradientLayer else { return }

        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0)
        gradientLayer.colors = [
            NSColor.white.withAlphaComponent(isHovering ? 0.2 : 0.14).cgColor,
            NSColor.white.withAlphaComponent(isHovering ? 0.09 : 0.05).cgColor,
            NSColor.clear.cgColor,
        ]
        gradientLayer.locations = [0, 0.5, 1]
    }
}
