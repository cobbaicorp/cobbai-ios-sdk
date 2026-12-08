import UIKit

extension UIColor {
    convenience init?(cobbaiHex: String) {
        guard let c = HexColor.components(cobbaiHex) else { return nil }
        self.init(red: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
    }
}

@MainActor
final class PlaceholderView: UIView {
    var onClose: (() -> Void)?
    var onRetry: (() -> Void)?

    private let closeButton = UIButton(type: .custom)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let unavailableStack = UIStackView()
    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let retryButton = UIButton(type: .custom)
    private(set) var mode: PlaceholderMode?

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .white
        layer.cornerRadius = SheetGeometry.topCornerRadius
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        accessibilityIdentifier = "cobbai-placeholder"

        closeButton.setImage(Self.closeGlyph(), for: .normal)
        closeButton.accessibilityIdentifier = "cobbai-placeholder-close"
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        spinner.color = UIColor(white: 0.45, alpha: 1)
        spinner.hidesWhenStopped = true

        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = UIColor(cobbaiHex: "#2D2D30")
        titleLabel.textAlignment = .center
        titleLabel.accessibilityTraits = .header
        titleLabel.numberOfLines = 0

        bodyLabel.font = .systemFont(ofSize: 14)
        bodyLabel.textColor = UIColor(cobbaiHex: "#4B4B52")
        bodyLabel.textAlignment = .center
        bodyLabel.numberOfLines = 0

        var retryConfiguration = UIButton.Configuration.plain()
        retryConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18)
        retryConfiguration.baseForegroundColor = UIColor(cobbaiHex: "#2D2D30")
        retryConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = .systemFont(ofSize: 15, weight: .semibold)
            return updated
        }
        retryButton.configuration = retryConfiguration
        retryButton.layer.cornerRadius = 12
        retryButton.layer.borderWidth = 1
        retryButton.layer.borderColor = UIColor(cobbaiHex: "#2D2D30")?.cgColor
        retryButton.accessibilityIdentifier = "cobbai-unavailable-retry"
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        unavailableStack.axis = .vertical
        unavailableStack.alignment = .center
        unavailableStack.spacing = 8
        unavailableStack.addArrangedSubview(titleLabel)
        unavailableStack.addArrangedSubview(bodyLabel)
        unavailableStack.setCustomSpacing(20, after: bodyLabel)
        unavailableStack.addArrangedSubview(retryButton)
        unavailableStack.accessibilityIdentifier = "cobbai-unavailable"

        for view in [spinner, unavailableStack, closeButton] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            unavailableStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            unavailableStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            unavailableStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(mode: PlaceholderMode, copy: ChatCopy) {
        self.mode = mode
        closeButton.accessibilityLabel = copy.close
        titleLabel.text = copy.unavailableTitle
        bodyLabel.text = copy.unavailableBody
        retryButton.setTitle(copy.retry, for: .normal)

        switch mode {
        case .loading:
            unavailableStack.isHidden = true
            spinner.startAnimating()
        case .unavailable:
            spinner.stopAnimating()
            unavailableStack.isHidden = false
        }
    }

    @objc private func closeTapped() { onClose?() }
    @objc private func retryTapped() { onRetry?() }

    private static func closeGlyph() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            let cg = context.cgContext
            cg.setStrokeColor((UIColor(cobbaiHex: "#2D2D30") ?? .darkGray).cgColor)
            cg.setLineWidth(2)
            cg.setLineCap(.round)
            let inset: CGFloat = 10 - 18 / (2 * 2.squareRoot())
            cg.move(to: CGPoint(x: inset, y: inset))
            cg.addLine(to: CGPoint(x: 20 - inset, y: 20 - inset))
            cg.move(to: CGPoint(x: 20 - inset, y: inset))
            cg.addLine(to: CGPoint(x: inset, y: 20 - inset))
            cg.strokePath()
        }
    }
}

@MainActor
final class LauncherButton: UIControl {
    static let size: CGFloat = 48
    static let edgeOffset: CGFloat = 16

    private let background = UIView()
    private let glyph = UIImageView(image: LauncherGlyph.image)
    private let badge = UIView()
    private let badgeLabel = UILabel()
    private var badgeWidth: NSLayoutConstraint?
    private(set) var isShown = false
    private var previousUnread = 0
    private var badgeVisible = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        accessibilityIdentifier = "cobbai-launcher"
        isAccessibilityElement = true
        accessibilityTraits = .button
        alpha = 0

        background.isUserInteractionEnabled = false
        background.layer.cornerRadius = 16
        background.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        layer.shadowColor = UIColor(cobbaiHex: "#555454")?.cgColor
        layer.shadowOpacity = 0.9
        layer.shadowRadius = 4
        layer.shadowOffset = .zero

        glyph.contentMode = .scaleAspectFit
        glyph.isUserInteractionEnabled = false

        badge.backgroundColor = UIColor(cobbaiHex: "#E25959")
        badge.layer.cornerRadius = 9
        badge.isUserInteractionEnabled = false
        badge.alpha = 0
        badge.accessibilityIdentifier = "cobbai-launcher-badge"
        badgeLabel.font = .systemFont(ofSize: 10, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center

        for view in [background, glyph, badge] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: 30),
            glyph.heightAnchor.constraint(equalToConstant: 30),
            badge.topAnchor.constraint(equalTo: topAnchor, constant: -4),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 4),
            badge.heightAnchor.constraint(equalToConstant: 18),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            badgeLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
            badgeLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 4),
            badgeLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds,
            byRoundingCorners: [.topLeft, .topRight, .bottomRight],
            cornerRadii: CGSize(width: 16, height: 16)
        ).cgPath
    }

    override var isHighlighted: Bool {
        didSet { background.alpha = isHighlighted ? 0.85 : 1 }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -4, dy: -4).contains(point)
    }

    func apply(_ launcher: ChatRenderState.Launcher, copy: ChatCopy, afterDismiss: Bool) {
        background.backgroundColor = UIColor(cobbaiHex: launcher.appearance.backgroundColor)
        glyph.tintColor = UIColor(cobbaiHex: launcher.appearance.textColor)
        accessibilityLabel = copy.launcherLabel
        accessibilityValue = copy.unreadValue(launcher.unreadTotal)
        applyUnread(launcher.unreadTotal)

        let wasShown = isShown
        isShown = launcher.shown
        isUserInteractionEnabled = launcher.shown
        accessibilityElementsHidden = !launcher.shown

        if !launcher.shown {
            layer.removeAllAnimations()
            alpha = 0
        } else if !wasShown {
            if afterDismiss {
                alpha = 1
            } else {
                alpha = 0
                UIView.animate(withDuration: ChatTiming.launcherFadeIn, delay: 0, options: [.curveLinear]) {
                    self.alpha = 1
                }
            }
        }
    }

    private func applyUnread(_ total: Int?) {
        let text = ChatRules.badgeText(total)
        let current = max(0, total ?? 0)
        badgeLabel.text = text

        if text.isEmpty {
            badge.layer.removeAllAnimations()
            badge.alpha = 0
            badge.transform = .identity
            badgeVisible = false
        } else if !badgeVisible {
            badgeVisible = true
            badge.alpha = 0
            badge.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            UIView.animate(withDuration: ChatTiming.launcherBadgeAppear, delay: 0, options: [.curveEaseOut]) {
                self.badge.alpha = 1
                self.badge.transform = .identity
            }
        } else if current > previousUnread {
            let half = ChatTiming.launcherBadgePulse / 2
            badge.alpha = 1
            UIView.animate(withDuration: half, delay: 0, options: [.curveEaseOut]) {
                self.badge.transform = CGAffineTransform(scaleX: 1.14, y: 1.14)
            } completion: { _ in
                UIView.animate(withDuration: half, delay: 0, options: [.curveEaseIn]) {
                    self.badge.transform = .identity
                }
            }
        }

        previousUnread = current
    }
}

@MainActor
final class InAppBannerView: UIControl {
    var onTap: ((InAppBanner) -> Void)?
    var onAutoHide: ((String) -> Void)?

    private let card = UIView()
    private let avatar = UIView()
    private let glyph = UIImageView(image: LauncherGlyph.image)
    private let senderLabel = UILabel()
    private let previewLabel = UILabel()
    private(set) var banner: InAppBanner?
    private var autoHideTask: Task<Void, Never>?

    static let maxWidth: CGFloat = 560

    override init(frame: CGRect) {
        super.init(frame: frame)

        isHidden = true
        accessibilityIdentifier = "cobbai-in-app-banner"
        isAccessibilityElement = true
        accessibilityTraits = .button

        card.isUserInteractionEnabled = false
        card.backgroundColor = .white
        card.layer.cornerRadius = 14
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.18
        card.layer.shadowRadius = 12
        card.layer.shadowOffset = CGSize(width: 0, height: 4)

        avatar.layer.cornerRadius = 18
        glyph.contentMode = .scaleAspectFit

        senderLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        senderLabel.textColor = UIColor(cobbaiHex: "#111827")
        senderLabel.numberOfLines = 1
        previewLabel.font = .systemFont(ofSize: 14)
        previewLabel.textColor = UIColor(cobbaiHex: "#374151")
        previewLabel.numberOfLines = 2

        let texts = UIStackView(arrangedSubviews: [senderLabel, previewLabel])
        texts.axis = .vertical
        texts.spacing = 2

        for view in [card, avatar, glyph, texts] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(card)
        card.addSubview(avatar)
        avatar.addSubview(glyph)
        card.addSubview(texts)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            avatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            avatar.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36),
            avatar.topAnchor.constraint(greaterThanOrEqualTo: card.topAnchor, constant: 12),
            glyph.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: 22),
            glyph.heightAnchor.constraint(equalToConstant: 22),
            texts.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
            texts.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            texts.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            texts.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isHighlighted: Bool {
        didSet { card.alpha = isHighlighted ? 0.92 : 1 }
    }

    func apply(_ next: InAppBanner?, appearance: LauncherAppearance, copy: ChatCopy) {
        avatar.backgroundColor = UIColor(cobbaiHex: appearance.backgroundColor)
        glyph.tintColor = UIColor(cobbaiHex: appearance.textColor)

        guard let next else {
            hide()
            return
        }
        guard next.key != banner?.key else { return }

        let hadBanner = banner != nil
        banner = next
        let sender = next.senderName ?? copy.bannerSenderFallback
        senderLabel.text = sender
        previewLabel.text = next.preview
        accessibilityLabel = "\(sender): \(next.preview)"
        accessibilityHint = copy.bannerHint
        isHidden = false
        layer.removeAllAnimations()

        if hadBanner {
            alpha = 1
            transform = .identity
        } else {
            alpha = 0
            transform = CGAffineTransform(translationX: 0, y: -16)
            UIView.animate(withDuration: ChatTiming.bannerAppear) {
                self.alpha = 1
                self.transform = .identity
            }
            UIAccessibility.post(notification: .announcement, argument: accessibilityLabel)
        }

        scheduleAutoHide(key: next.key)
    }

    private func scheduleAutoHide(key: String) {
        autoHideTask?.cancel()
        autoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(ChatTiming.bannerAutoHide * 1_000_000_000))
            guard !Task.isCancelled, let self, self.banner?.key == key else { return }
            UIView.animate(withDuration: ChatTiming.bannerFadeOut) {
                self.alpha = 0
            } completion: { finished in
                guard finished, self.banner?.key == key else { return }
                self.onAutoHide?(key)
            }
        }
    }

    private func hide() {
        autoHideTask?.cancel()
        layer.removeAllAnimations()
        banner = nil
        isHidden = true
        alpha = 0
    }

    @objc private func tapped() {
        guard let banner else { return }
        onTap?(banner)
    }
}
