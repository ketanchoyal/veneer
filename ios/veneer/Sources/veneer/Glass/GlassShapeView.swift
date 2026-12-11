import UIKit

/// One glass shape. Content (SF Symbol / label) is native so it gets the
/// system's vibrant treatment on glass — Flutter pixels can only ever sit
/// *under* this layer, never inside it.
@available(iOS 26.0, *)
final class GlassShapeView: UIVisualEffectView, UITextFieldDelegate {
  let id: Int
  var onTap: ((Int) -> Void)?
  var onMenu: ((Int, Int) -> Void)?
  var onSearch: ((Int, String, Any) -> Void)?
  var onSegment: ((Int, Int) -> Void)?
  private(set) var isInteractive = false
  private(set) var isShown = false
  /// A plain menu anchor over Flutter content: touches fall through to
  /// Flutter, so a drag that starts on it still scrolls, and Dart opens the
  /// menu on a tap (`openMenu`).
  private var opensMenuFromFlutter = false
  /// Latest visibility requested by Flutter; `isShown` catches up async.
  var targetVisible = false

  /// Owning group and clip scope, as last placed by `GlassLayerView`.
  var groupId = 0
  var clipId = 0

  private var glass = UIGlassEffect(style: .regular)
  /// No glass at all (`GlassStyle.none`): the effect stays nil while shown.
  private var plain = false
  private let stack = UIStackView()
  /// A plain shape's flat fill in its tint: a capsule or the shape's corners,
  /// shown and hidden with the shape (a selection platter, say).
  private let fill = UIView()
  private var fillRadius: CGFloat?
  private let imageView = UIImageView()
  private let label = UILabel()
  private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
  /// Covers the shape when it has a menu, so a tap opens the `UIMenu`
  /// growing out of the glass.
  private var menuButton: MenuAnchorButton?
  /// Present when the shape is a search field: a real `UISearchTextField`
  /// with a clear background, so the shape's glass is its capsule.
  private var searchField: UISearchTextField?
  private var searchMicrophone: UIButton?
  private var searchMicrophoneActive = false
  private var systemSearchImage: UIImage?
  /// Present when the shape is a segment bar: equal-width buttons over a
  /// highlight capsule that slides to the selected one.
  private var segmentHost: UIView?
  private var segmentButtons: [UIButton] = []
  private let selectionView = UIView()
  private var segments: GlassSegmentsConfig?
  /// UIKit's segmented control, when the segments ask for it (`system`):
  /// its selection platter and the lens a press and drag lift are UIKit's.
  private var systemBar: UISegmentedControl?

  /// Default for glyphs and SVGs: matches an SF Symbol at the body text style.
  private static let iconSize: CGFloat = 22

  init(id: Int) {
    self.id = id
    super.init(effect: nil)
    cornerConfiguration = .capsule()

    fill.isUserInteractionEnabled = false
    fill.frame = contentView.bounds
    fill.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    fill.layer.cornerCurve = .continuous
    fill.alpha = 0
    contentView.insertSubview(fill, at: 0)

    stack.axis = .horizontal
    stack.alignment = .center
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    imageView.preferredSymbolConfiguration = .init(textStyle: .body, scale: .medium)
    imageView.contentMode = .scaleAspectFit
    label.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
    label.adjustsFontForContentSizeCategory = true
    stack.addArrangedSubview(imageView)
    stack.addArrangedSubview(label)
    contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
    ])
    stack.alpha = 0
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func apply(_ c: GlassShapeConfig) {
    // Light or dark glass, its content too, as the app asks.
    if overrideUserInterfaceStyle != c.appearance { overrideUserInterfaceStyle = c.appearance }
    // The layer then places it in a container of this appearance: iOS draws
    // a container's glass in the container's appearance.
    let g = UIGlassEffect(style: c.clear ? .clear : .regular)
    g.tintColor = c.tint
    g.isInteractive = c.interactive && c.search == nil && c.segments == nil
    glass = g
    plain = c.plain
    if isShown { effect = plain ? nil : g }
    fill.backgroundColor = c.plain ? c.tint : nil
    fillRadius = c.cornerRadius
    setNeedsLayout()

    let menu = NativeMenu.make(c.menu, id: "\(id)", title: c.menuTitle) { [weak self] item in
      guard let self, let index = Int(item.components(separatedBy: ".menu").last ?? "") else { return }
      self.onMenu?(self.id, index)
    }
    isInteractive = c.interactive || menu != nil || c.search != nil || c.segments != nil
    opensMenuFromFlutter = c.plain && menu != nil && !c.interactive && c.search == nil && c.segments == nil
    if c.interactive && menu == nil && c.search == nil && c.segments == nil {
      addGestureRecognizer(tap)
    } else {
      removeGestureRecognizer(tap)
    }
    applySearch(c.search)
    applySegments(c.segments)
    if let menu {
      let button = menuButton ?? {
        let b = MenuAnchorButton(type: .custom)
        b.showsMenuAsPrimaryAction = true
        // Keep the Dart order even when the menu opens upward.
        b.preferredMenuElementOrder = .fixed
        b.frame = contentView.bounds
        b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(b)
        menuButton = b
        return b
      }()
      button.menu = menu
      button.accessibilityLabel = c.label
      button.previewsFlutterContent = opensMenuFromFlutter
    } else {
      menuButton?.removeFromSuperview()
      menuButton = nil
    }

    if let r = c.cornerRadius {
      cornerConfiguration = .corners(radius: .fixed(r))
    } else {
      cornerConfiguration = .capsule()
    }

    // Symbols take the body text style via preferredSymbolConfiguration;
    // glyphs and SVGs render at the matching size as template images.
    imageView.preferredSymbolConfiguration =
      c.iconSize.map { UIImage.SymbolConfiguration(pointSize: $0) } ?? .init(textStyle: .body, scale: .medium)
    imageView.image = c.icon.flatMap {
      NativeIconRenderer.shared.image(for: $0, pointSize: $0.isSymbol ? c.iconSize : c.iconSize ?? Self.iconSize)
    }
    imageView.isHidden = imageView.image == nil
    label.text = c.label
    label.isHidden = (c.label ?? "").isEmpty
    imageView.tintColor = c.foreground ?? .label
    label.textColor = c.foreground ?? .label
    accessibilityLabel = c.label
    isAccessibilityElement = c.interactive && menu == nil
    accessibilityTraits = c.interactive ? .button : .none
  }

  /// Materialize / dematerialize by animating `effect`, never `alpha`:
  /// a `UIVisualEffectView` with alpha < 1 renders incorrectly.
  /// [animated] false changes it at once (a shape Flutter content grows
  /// out of, hidden as it starts).
  func setVisible(_ visible: Bool, animated: Bool = true) {
    guard visible != isShown else { return }
    isShown = visible
    if !visible { searchField?.resignFirstResponder() }
    let apply = {
      self.effect = visible && !self.plain ? self.glass : nil
      self.stack.alpha = visible ? 1 : 0
      self.fill.alpha = visible ? 1 : 0
      self.searchField?.alpha = visible ? 1 : 0
      self.segmentHost?.alpha = visible ? 1 : 0
      self.systemBar?.alpha = visible ? 1 : 0
    }
    // Hidden outright once faded: on iOS 26.0 a glass container goes on
    // drawing a shape whose effect is gone, as a blank capsule.
    if visible { isHidden = false }
    let hideIfStillHidden = { (_: Bool) in if !self.isShown { self.isHidden = true } }
    if animated {
      UIView.animate(withDuration: visible ? 0.3 : 0.2, animations: apply, completion: hideIfStillHidden)
    } else {
      UIView.performWithoutAnimation(apply)
      hideIfStillHidden(true)
    }
  }

  func dematerialize(completion: @escaping () -> Void) {
    isShown = false
    targetVisible = false
    searchField?.resignFirstResponder()
    UIView.animate(withDuration: 0.2, animations: {
      self.effect = nil
      self.stack.alpha = 0
      self.fill.alpha = 0
      self.searchField?.alpha = 0
      self.segmentHost?.alpha = 0
      self.systemBar?.alpha = 0
    }, completion: { _ in completion() })
  }

  /// Hidden and non-interactive shapes must be transparent to hit testing,
  /// or they shadow interactive shapes beneath them (e.g. an offstage
  /// page's pill under an onstage button) and the touch falls to Flutter.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard isInteractive, isShown, !opensMenuFromFlutter else { return nil }
    return super.hitTest(point, with: event)
  }

  @objc private func handleTap() { onTap?(id) }

  func openMenu() {
    guard isShown, let menuButton else { return }
    menuButton.performPrimaryAction()
  }

  // MARK: - Segments

  private static let defaultSelectionColor = UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.18) : UIColor(white: 1, alpha: 0.85)
  }

  private func applySegments(_ config: GlassSegmentsConfig?) {
    if let config, config.system {
      applySystemBar(config)
      return
    }
    systemBar?.removeFromSuperview()
    systemBar = nil
    guard let config else {
      segmentHost?.removeFromSuperview()
      segmentHost = nil
      segmentButtons = []
      segments = nil
      return
    }
    stack.isHidden = true
    let previous = segments
    segments = config

    let host = segmentHost ?? {
      let view = UIView(frame: contentView.bounds)
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.alpha = isShown ? 1 : 0
      selectionView.isUserInteractionEnabled = false
      view.addSubview(selectionView)
      contentView.addSubview(view)
      segmentHost = view
      return view
    }()

    if previous?.signature != config.signature {
      segmentButtons.forEach { $0.removeFromSuperview() }
      segmentButtons = config.items.enumerated().map { index, item in
        let button = UIButton(type: .custom)
        if let icon = item.icon {
          let image = NativeIconRenderer.shared.image(
            for: icon,
            pointSize: config.iconSize
          )
          button.setImage(icon.isSymbol ? image : image?.withRenderingMode(.alwaysTemplate), for: .normal)
          button.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: config.iconSize), forImageIn: .normal)
        } else {
          button.setTitle(item.label, for: .normal)
          button.titleLabel?.font = .systemFont(ofSize: config.iconSize)
        }
        button.accessibilityLabel = item.label
        button.addAction(UIAction { [weak self] _ in
          guard let self else { return }
          self.onSegment?(self.id, index)
        }, for: .touchUpInside)
        host.addSubview(button)
        return button
      }
      // In place at once: new buttons drawn before the next layout would
      // show for a frame at zero size, the icons in a heap.
      if previous != nil, !host.bounds.isEmpty {
        UIView.performWithoutAnimation { layoutSegments() }
      }
    }

    selectionView.backgroundColor = config.selectionColor ?? Self.defaultSelectionColor
    for (index, button) in segmentButtons.enumerated() {
      let color = index == config.selected
        ? config.selectedForeground ?? .label
        : config.foreground ?? .secondaryLabel
      button.tintColor = color
      button.setTitleColor(color, for: .normal)
      button.accessibilityTraits = index == config.selected ? [.button, .selected] : .button
    }

    let selectionMoved = previous != nil && previous?.selected != config.selected
    if selectionMoved {
      UIView.animate(
        withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
        options: [.beginFromCurrentState, .allowUserInteraction]
      ) { self.layoutSegments() }
    } else {
      setNeedsLayout()
    }
  }

  /// UIKit's segmented control over the shape's glass, edge to edge, so
  /// its track is the shape's capsule and its platter sits inside it: its
  /// selection platter, and the lens a press and drag lift out of it (iOS
  /// 26), are UIKit's; a pick comes back as a segment, and a tap on the
  /// selected one too.
  private func applySystemBar(_ config: GlassSegmentsConfig) {
    segmentHost?.removeFromSuperview()
    segmentHost = nil
    segmentButtons = []
    stack.isHidden = true
    let previous = segments
    segments = config
    let bar = systemBar ?? {
      let bar = UISegmentedControl()
      bar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      // The track is the shape's glass, not a fill of its own. (A
      // background image would turn off the selection platter and lens.)
      bar.backgroundColor = .clear
      // Shown and hidden with the shape, as its other content is.
      bar.alpha = isShown ? 1 : 0
      bar.addAction(UIAction { [weak self] _ in
        guard let self, let bar = self.systemBar else { return }
        self.onSegment?(self.id, bar.selectedSegmentIndex)
      }, for: .valueChanged)
      // A tap on the selected segment, which UIKit does not report.
      let reselect = UITapGestureRecognizer(target: self, action: #selector(handleSystemReselect(_:)))
      reselect.cancelsTouchesInView = false
      bar.addGestureRecognizer(reselect)
      contentView.addSubview(bar)
      systemBar = bar
      return bar
    }()
    bar.frame = contentView.bounds
    if previous?.signature != config.signature || bar.numberOfSegments != config.items.count {
      bar.removeAllSegments()
      for (index, item) in config.items.enumerated() {
        let image = item.icon.flatMap {
          NativeIconRenderer.shared.image(for: $0, pointSize: config.iconSize)
        }?.withRenderingMode(.alwaysTemplate)
        if let image {
          bar.insertSegment(with: image, at: index, animated: false)
        } else {
          bar.insertSegment(withTitle: item.label, at: index, animated: false)
        }
      }
    }
    bar.selectedSegmentTintColor = config.selectionColor
      ?? UIColor(white: 0, alpha: 0.32)
    let normal = config.foreground ?? .secondaryLabel
    let selected = config.selectedForeground ?? .white
    bar.setTitleTextAttributes([.foregroundColor: normal], for: .normal)
    bar.setTitleTextAttributes([.foregroundColor: selected], for: .selected)
    bar.tintColor = normal
    if bar.selectedSegmentIndex != config.selected {
      bar.selectedSegmentIndex = config.items.indices.contains(config.selected)
        ? config.selected : UISegmentedControl.noSegment
    }
  }

  @objc private func handleSystemReselect(_ tap: UITapGestureRecognizer) {
    guard let bar = systemBar, let config = segments, bar.numberOfSegments > 0 else { return }
    let width = bar.bounds.width / CGFloat(bar.numberOfSegments)
    let index = min(max(Int(tap.location(in: bar).x / width), 0), bar.numberOfSegments - 1)
    if index == config.selected, index == bar.selectedSegmentIndex {
      onSegment?(id, index)
    }
  }

  private func layoutSegments() {
    guard let config = segments, let host = segmentHost, !segmentButtons.isEmpty else { return }
    let bounds = host.bounds
    let inset = config.padding
    let width = (bounds.width - inset * 2) / CGFloat(segmentButtons.count)
    let height = bounds.height - inset * 2
    for (index, button) in segmentButtons.enumerated() {
      button.frame = CGRect(x: inset + CGFloat(index) * width, y: inset, width: width, height: height)
    }
    let selected = config.selected
    selectionView.isHidden = !segmentButtons.indices.contains(selected)
    if segmentButtons.indices.contains(selected) {
      selectionView.frame = segmentButtons[selected].frame
      selectionView.layer.cornerRadius = height / 2
      selectionView.layer.cornerCurve = .continuous
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layoutSegments()
    if let bar = systemBar, segments != nil {
      bar.frame = contentView.bounds
    }
    let capsule = min(bounds.width, bounds.height) / 2
    fill.layer.cornerRadius = min(fillRadius ?? capsule, capsule)
  }

  // MARK: - Search

  private func applySearch(_ config: GlassSearchConfig?) {
    guard let config else {
      searchField?.removeFromSuperview()
      searchField = nil
      stack.isHidden = false
      return
    }
    stack.isHidden = true
    let field = searchField ?? makeSearchField()
    field.placeholder = config.placeholder
    field.accessibilityLabel = config.placeholder
    if field.text != config.text { field.text = config.text }
    applySearchIcon(config, to: field)
    applySearchMicrophone(config, to: field)
  }

  private func applySearchIcon(_ config: GlassSearchConfig, to field: UISearchTextField) {
    guard let imageView = field.leftView as? UIImageView else { return }
    if systemSearchImage == nil { systemSearchImage = imageView.image }
    imageView.image = config.searchIcon.map { searchAccessoryImage($0, size: config.iconSize) } ?? systemSearchImage
    imageView.sizeToFit()
  }

  private func searchAccessoryImage(_ icon: NativeIconDescriptor, size: CGFloat) -> UIImage? {
    NativeIconRenderer.shared.image(for: icon, pointSize: size)?.withRenderingMode(.alwaysTemplate)
  }

  private func applySearchMicrophone(_ config: GlassSearchConfig, to field: UISearchTextField) {
    searchMicrophoneActive = config.microphone && config.microphoneActive
    guard config.microphone else {
      field.rightView = nil
      searchMicrophone = nil
      return
    }
    let button = searchMicrophone ?? makeSearchMicrophone()
    let appIcon = config.microphoneActive
      ? config.microphoneActiveIcon ?? config.microphoneIcon
      : config.microphoneIcon
    let symbol = UIImage.SymbolConfiguration(textStyle: .body)
    button.setImage(
      appIcon.flatMap { searchAccessoryImage($0, size: config.iconSize) }
        ?? UIImage(systemName: config.microphoneActive ? "mic.fill" : "mic", withConfiguration: symbol),
      for: .normal
    )
    button.tintColor = config.microphoneActive ? .label : .secondaryLabel
    field.rightView = button
    updateSearchMicrophoneVisibility()
  }

  private func makeSearchMicrophone() -> UIButton {
    let button = UIButton(type: .system)
    button.accessibilityLabel = NSLocalizedString("Dictate", comment: "Search field microphone")
    button.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
    button.addTarget(self, action: #selector(searchMicrophoneTapped), for: .touchUpInside)
    searchMicrophone = button
    return button
  }

  private func updateSearchMicrophoneVisibility() {
    guard let field = searchField else { return }
    let empty = field.text?.isEmpty ?? true
    field.rightViewMode = searchMicrophone != nil && (empty || searchMicrophoneActive) ? .always : .never
  }

  @objc private func searchMicrophoneTapped() { onSearch?(id, "mic", true) }

  private func makeSearchField() -> UISearchTextField {
    let field = UISearchTextField()
    field.translatesAutoresizingMaskIntoConstraints = false
    field.borderStyle = .none
    field.backgroundColor = .clear
    field.font = .preferredFont(forTextStyle: .body)
    field.adjustsFontForContentSizeCategory = true
    field.returnKeyType = .search
    field.clearButtonMode = .whileEditing
    field.autocorrectionType = .no
    field.delegate = self
    field.alpha = isShown ? 1 : 0
    field.addTarget(self, action: #selector(searchChanged), for: .editingChanged)
    field.addTarget(self, action: #selector(searchBegan), for: .editingDidBegin)
    field.addTarget(self, action: #selector(searchEnded), for: .editingDidEnd)
    contentView.addSubview(field)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.searchInset),
      field.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.searchInset),
      field.topAnchor.constraint(equalTo: contentView.topAnchor),
      field.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
    searchField = field
    return field
  }

  /// Horizontal room between the glass capsule's edge and the field's
  /// magnifier / clear button.
  private static let searchInset: CGFloat = 8

  func searchCommand(_ command: String) {
    guard let field = searchField else { return }
    switch command {
    case "focus": field.becomeFirstResponder()
    case "blur": field.resignFirstResponder()
    case "clear":
      field.text = ""
      searchChanged()
    default: break
    }
  }

  @objc private func searchChanged() {
    updateSearchMicrophoneVisibility()
    onSearch?(id, "text", searchField?.text ?? "")
  }
  @objc private func searchBegan() { onSearch?(id, "focus", true) }
  @objc private func searchEnded() { onSearch?(id, "focus", false) }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    onSearch?(id, "submit", textField.text ?? "")
    textField.resignFirstResponder()
    return true
  }

  func textFieldShouldClear(_ textField: UITextField) -> Bool {
    DispatchQueue.main.async { [weak self] in self?.searchChanged() }
    return true
  }
}

private extension UIFont {
  func withWeight(_ weight: UIFont.Weight) -> UIFont {
    let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
    return UIFont(descriptor: descriptor, size: 0)
  }
}

/// The button a menu shape opens its `UIMenu` from. Over Flutter content
/// (a [GlassStyle.none] anchor) it is invisible, and UIKit's menu morph would
/// collapse back into it as a Liquid Glass droplet that warps the Flutter
/// widget under it. With no preview there UIKit fades the menu out instead.
@available(iOS 26.0, *)
final class MenuAnchorButton: UIButton {
  var previewsFlutterContent = false

  private static let previewSelectors: Set<Selector> = [
    #selector(UIContextMenuInteractionDelegate.contextMenuInteraction(_:configuration:highlightPreviewForItemWithIdentifier:)),
    #selector(UIContextMenuInteractionDelegate.contextMenuInteraction(_:configuration:dismissalPreviewForItemWithIdentifier:)),
  ]

  /// A glass anchor keeps UIKit's own menu morph: it only claims the preview
  /// methods when it has a preview to replace. UIButton doesn't implement
  /// them in every SDK, so forwarding to `super` would be an unrecognized
  /// selector.
  override func responds(to aSelector: Selector!) -> Bool {
    if let aSelector, Self.previewSelectors.contains(aSelector), !previewsFlutterContent {
      return UIButton.instancesRespond(to: aSelector)
    }
    return super.responds(to: aSelector)
  }

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configuration: UIContextMenuConfiguration,
    highlightPreviewForItemWithIdentifier identifier: any NSCopying
  ) -> UITargetedPreview? {
    let selector = #selector(
      UIContextMenuInteractionDelegate.contextMenuInteraction(_:configuration:highlightPreviewForItemWithIdentifier:))
    guard !previewsFlutterContent, UIButton.instancesRespond(to: selector) else { return nil }
    return super.contextMenuInteraction(
      interaction, configuration: configuration, highlightPreviewForItemWithIdentifier: identifier)
  }

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configuration: UIContextMenuConfiguration,
    dismissalPreviewForItemWithIdentifier identifier: any NSCopying
  ) -> UITargetedPreview? {
    let selector = #selector(
      UIContextMenuInteractionDelegate.contextMenuInteraction(_:configuration:dismissalPreviewForItemWithIdentifier:))
    guard !previewsFlutterContent, UIButton.instancesRespond(to: selector) else { return nil }
    return super.contextMenuInteraction(
      interaction, configuration: configuration, dismissalPreviewForItemWithIdentifier: identifier)
  }
}
