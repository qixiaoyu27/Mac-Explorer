import AppKit
import ExplorerCore
import QuartzCore

enum ExplorerMenuSelectionPlacement {
  case separateColumn, iconColumn
}

enum ExplorerMenuStyle {
  case standard, addressContext
}

struct ExplorerMenuItem {
  var title: String
  var icon: String? = nil
  // Plain commands omit checked. An unchecked toggle still needs room for its mark.
  var checked: Bool? = nil
  var radio = false
  var selectionPlacement: ExplorerMenuSelectionPlacement = .separateColumn
  var enabled = true
  var divider = false
  var shortcut = ""
  var children: [ExplorerMenuItem] = []
  var loadChildren: (() async -> [ExplorerMenuItem])? = nil
  var applicationImage: NSImage? = nil
  var action: (() -> Void)? = nil

  var hasSubmenu: Bool { !children.isEmpty || loadChildren != nil }
  var showsSelectionInIconColumn: Bool { checked == true && selectionPlacement == .iconColumn }
}

private enum MenuAppearance {
  static let background = ExplorerPalette.dynamic(0xfcfcfc, 0x2c2c2c)
  static let border = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 15.0 / 255, darkAlpha: 18.0 / 255)
  static let divider = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 15.0 / 255, darkAlpha: 21.0 / 255)
  static let hover = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 9.0 / 255, darkAlpha: 15.0 / 255)
  static let pressed = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 6.0 / 255, darkAlpha: 10.0 / 255)
  static let secondary = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 158.0 / 255, darkAlpha: 197.0 / 255)
  static let tertiary = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 114.0 / 255, darkAlpha: 135.0 / 255)
  static let disabled = ExplorerPalette.dynamic(0, 0xffffff, lightAlpha: 92.0 / 255, darkAlpha: 93.0 / 255)
}

struct MenuLayout {
  static let panelInset: CGFloat = 1
  static let inset: CGFloat = 3
  static let captionFontSize: CGFloat = 12
  static let separatorWidth: CGFloat = 5
  static let iconSize: CGFloat = 16
  static let checkSize: CGFloat = 12
  static let radioSize: CGFloat = 5
  static let columnSpacing: CGFloat = 11
  let rowInset: CGFloat
  let highlightInset: CGFloat
  private let textInset: CGFloat
  private let markerWidth: CGFloat
  let iconX: CGFloat
  let titleX: CGFloat
  let shortcutFont: NSFont
  let shortcutWidth: CGFloat
  let contentWidth: CGFloat

  init(_ items: [ExplorerMenuItem], hasQuickActions: Bool = false, style: ExplorerMenuStyle = .standard) {
    rowInset = style == .addressContext ? 4 : Self.inset
    highlightInset = style == .addressContext ? 0 : 2
    let textInset: CGFloat = style == .addressContext ? 11 : 12
    self.textInset = textInset
    let hasIcons = items.contains { $0.icon != nil || $0.applicationImage != nil || $0.selectionPlacement == .iconColumn }
    let separateMarks = items.filter { $0.selectionPlacement == .separateColumn }
    let hasCheckmark = separateMarks.contains { $0.checked != nil && !$0.radio }
    let hasRadio = separateMarks.contains(where: \.radio)
    markerWidth = max(hasCheckmark ? Self.checkSize : 0, hasRadio ? Self.radioSize : 0)
    iconX = textInset + (markerWidth > 0 ? markerWidth + Self.columnSpacing : 0)
    let titleX = iconX + (hasIcons ? Self.iconSize + Self.columnSpacing : 0)
    self.titleX = titleX
    let caption = hasQuickActions ? ExplorerTypography.font(ofSize: Self.captionFontSize) : ExplorerTypography.font()
    shortcutFont = caption
    let shortcutWidth = ceil(items.map { ($0.shortcut as NSString).size(withAttributes: [.font: caption]).width }.max() ?? 0)
    self.shortcutWidth = shortcutWidth
    let titleFont = ExplorerTypography.font()
    contentWidth = items.map { item in
      let titleWidth = ceil((item.title as NSString).size(withAttributes: [.font: titleFont]).width)
      return titleX + titleWidth + Self.trailingWidth(for: item, shortcutWidth: shortcutWidth, textInset: textInset)
    }.max() ?? 0
  }

  private static func trailingWidth(for item: ExplorerMenuItem, shortcutWidth: CGFloat, textInset: CGFloat) -> CGFloat {
    let accelerator = item.shortcut.isEmpty ? 0 : 24 + shortcutWidth
    return textInset + accelerator + (item.hasSubmenu ? 36 : 0)
  }

  func trailingWidth(for item: ExplorerMenuItem) -> CGFloat {
    Self.trailingWidth(for: item, shortcutWidth: shortcutWidth, textInset: textInset)
  }

  func selectionMarkFrame(for item: ExplorerMenuItem, midY: CGFloat) -> NSRect {
    let size = item.radio ? Self.radioSize : Self.checkSize
    let centerX = item.showsSelectionInIconColumn ? iconX + Self.iconSize / 2 : textInset + markerWidth / 2
    return NSRect(x: centerX - size / 2, y: midY - size / 2, width: size, height: size)
  }

  func fittedWidth(quickWidth: CGFloat = 0) -> CGFloat {
    let outerInsets = 2 * (rowInset + Self.panelInset)
    return max(136, min(440, contentWidth + outerInsets), quickWidth + outerInsets)
  }
}

private final class MenuPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

final class ExplorerPopUpButton: NSPopUpButton {
  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    window?.makeFirstResponder(self)
    performClick(nil)
  }

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 36, 49, 76, 125, 126: performClick(nil)
    default: super.keyDown(with: event)
    }
  }

  override func accessibilityPerformPress() -> Bool {
    guard isEnabled, window != nil else { return false }
    performClick(nil)
    return true
  }

  override func performClick(_ sender: Any?) {
    guard isEnabled, !itemArray.isEmpty else { return }
    let items = itemArray.map { item in
      ExplorerMenuItem(title: item.title, checked: item === selectedItem, radio: true, enabled: item.isEnabled, action: { [weak self] in
        guard let self else { return }
        self.select(item)
        self.sendAction(self.action, to: self.target)
      })
    }
    ExplorerMenu.present(items, below: self)
  }
}

final class ExplorerMenu: NSObject {
  private static var current: ExplorerMenu?
  private let panel: MenuPanel
  private let shadowPanel: NSPanel
  private var child: ExplorerMenu?
  private var monitor: Any?
  private var quickButtons: [MenuQuickAction] = []
  private var rows: [MenuRow] = []
  private let hoverPillLayer = CALayer()
  private var hoverPillVisible = false
  private var hoverInset: CGFloat = 2
  private var surfaceView: SurfaceView?
  private var selected = -1
  private var loadingChildren: Task<Void, Never>?
  private weak var parent: ExplorerMenu?
  private weak var owner: NSWindow?

  static func present(_ items: [ExplorerMenuItem], below view: NSView) {
    guard let window = view.window else { return }
    let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
    show(items, at: NSPoint(x: rect.minX, y: rect.minY - 5), owner: window)
  }
  static func show(_ items: [ExplorerMenuItem], at point: NSPoint, owner: NSWindow, quickActions: [ExplorerMenuItem] = [], style: ExplorerMenuStyle = .standard) {
    dismiss()
    let menu = ExplorerMenu(items: items, at: point, owner: owner, quickActions: quickActions, style: style)
    current = menu
    menu.panel.makeKeyAndOrderFront(nil)
    menu.animatePresentation(isSubmenu: false)
    menu.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak menu] event in
      guard let menu else { return event }
      if event.type == .keyDown { return menu.handleKey(event) ? nil : event }
      if !menu.contains(event.window) { dismiss() }
      return event
    }
  }
  static func dismiss() { current?.close(); current = nil }

  static func fittedWidth(_ items: [ExplorerMenuItem]) -> CGFloat {
    MenuLayout(items).fittedWidth()
  }

  private init(items: [ExplorerMenuItem], at point: NSPoint, owner: NSWindow, parent: ExplorerMenu? = nil, quickActions: [ExplorerMenuItem] = [], style: ExplorerMenuStyle = .standard) {
    self.owner = owner; self.parent = parent
    let hasQuickActions = !quickActions.isEmpty
    let layout = MenuLayout(items, hasQuickActions: hasQuickActions, style: style)
    let quickSizes = quickActions.map { MenuQuickAction.fittedSize($0.title) }
    let inset = MenuLayout.inset
    let buttonHeight = quickSizes.map(\.height).max() ?? 0
    let quickWidth = quickSizes.reduce(0) { $0 + $1.width } + CGFloat(max(0, quickSizes.count - 1)) * MenuLayout.separatorWidth
    let width = layout.fittedWidth(quickWidth: quickWidth)
    let topInset = hasQuickActions ? buttonHeight + 2 * inset + 2 : 1
    let rowHeight = max(32, ExplorerTypography.lineHeight + 13)
    let dividerHeight: CGFloat = 9
    let documentHeight = CGFloat(items.count) * rowHeight + CGFloat(items.filter(\.divider).count) * dividerHeight + 2 * inset
    let fullHeight = topInset + documentHeight + 1
    let screen = owner.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
    let viewport = owner.contentView.map { owner.convertToScreen($0.convert($0.bounds, to: nil)) } ?? owner.frame
    let region = viewport.intersection(screen)
    let height = min(fullHeight, max(50, region.height - 8))
    let proposedX = parent != nil && point.x + width > region.maxX ? parent!.panel.frame.minX - width - 5 : point.x
    let origin = NSPoint(x: max(region.minX + 4, min(proposedX, region.maxX - width - 4)), y: max(region.minY + 4, min(point.y - height, region.maxY - height - 4)))
    panel = MenuPanel(contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    shadowPanel = NSPanel(contentRect: panel.frame.insetBy(dx: -MenuShadowSurface.padding, dy: -MenuShadowSurface.padding), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    super.init()
    panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
    panel.level = .popUpMenu; panel.isReleasedWhenClosed = false
    shadowPanel.backgroundColor = .clear; shadowPanel.isOpaque = false; shadowPanel.hasShadow = false
    shadowPanel.level = panel.level; shadowPanel.isReleasedWhenClosed = false
    shadowPanel.ignoresMouseEvents = true
    shadowPanel.contentView = MenuShadowSurface(frame: NSRect(origin: .zero, size: shadowPanel.frame.size))
    panel.addChildWindow(shadowPanel, ordered: .below)
    let background = MenuSurface(frame: NSRect(x: 0, y: 0, width: width, height: height))
    panel.contentView = background
    let panelInset = MenuLayout.panelInset
    let scroll = ExplorerScrollView(frame: NSRect(x: panelInset, y: topInset, width: width - 2 * panelInset, height: max(0, height - topInset - 1)))
    scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
    let surface = SurfaceView(frame: NSRect(x: 0, y: 0, width: scroll.frame.width, height: documentHeight))
    surface.color = .clear
    surface.wantsLayer = true
    surfaceView = surface
    hoverInset = layout.highlightInset
    hoverPillLayer.cornerRadius = 4
    hoverPillLayer.zPosition = 0.5
    hoverPillLayer.opacity = 0
    surface.layer?.addSublayer(hoverPillLayer)
    scroll.documentView = surface; background.addSubview(scroll)
    let contentWidth = scroll.contentSize.width
    surface.frame.size.width = contentWidth
    if hasQuickActions {
      background.focusRingType = .none
      panel.initialFirstResponder = background
      var x = 1 + inset
      for (index, (item, size)) in zip(quickActions, quickSizes).enumerated() {
        if index > 0 {
          let separator = SurfaceView(frame: NSRect(x: x + 2, y: 1 + inset + 8, width: 1, height: buttonHeight - 16))
          separator.color = MenuAppearance.divider
          background.addSubview(separator)
          x += MenuLayout.separatorWidth
        }
        let button = MenuQuickAction(item: item)
        button.frame = NSRect(x: x, y: 1 + inset, width: size.width, height: buttonHeight)
        button.fill.install(behind: button, in: background)
        quickButtons.append(button)
        x += size.width
      }
      let line = SurfaceView(frame: NSRect(x: 1, y: topInset - 1, width: width - 2, height: 1))
      line.color = MenuAppearance.divider
      background.addSubview(line)
    }
    let rowWidth = contentWidth - 2 * layout.rowInset
    var y = inset
    for item in items {
      if item.divider {
        let separator = SurfaceView(frame: NSRect(x: layout.rowInset, y: y + 4, width: rowWidth, height: 1))
        separator.color = MenuAppearance.divider
        surface.addSubview(separator); y += dividerHeight
      }
      let row = MenuRow(item: item, frame: NSRect(x: layout.rowInset, y: y, width: rowWidth, height: rowHeight), menuLayout: layout)
      let index = rows.count
      row.wantsLayer = true
      row.layer?.zPosition = 1
      row.hover = { [weak self] in self?.highlight(index) }
      row.unhover = { [weak self] in self?.unhighlight(index) }
      row.pressChanged = { [weak self] pressed in self?.updateHoverPill(index: index, pressed: pressed) }
      row.perform = { [weak self] in self?.activate(index) }
      surface.addSubview(row)
      rows.append(row); y += rowHeight
    }
    owner.addChildWindow(panel, ordered: .above)
  }
  private func contains(_ window: NSWindow?) -> Bool { window === panel || child?.contains(window) == true }
  private func closeChild() {
    loadingChildren?.cancel(); loadingChildren = nil
    child?.close(); child = nil
    if rows.indices.contains(selected) { rows[selected].submenuOpen = false }
  }
  private func close() {
    closeChild()
    if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    panel.removeChildWindow(shadowPanel); shadowPanel.orderOut(nil)
    owner?.removeChildWindow(panel); panel.orderOut(nil)
  }
  private func animatePresentation(isSubmenu: Bool) {
    if let content = panel.contentView {
      let anchor = CGPoint(x: isSubmenu ? 0 : content.bounds.minX + min(36, content.bounds.width * 0.25), y: 0)
      ExplorerMotion.animateEntrance(
        of: content,
        anchorCenter: anchor,
        fromScale: 0.955,
        fromOffset: isSubmenu ? CGPoint(x: -6, y: 0) : CGPoint(x: 0, y: -5),
        fromOpacity: 0.2,
        maxDuration: 0.15,
        key: "explorer.menu.open"
      )
    }
    if let shadowContent = shadowPanel.contentView, let shadowLayer = ExplorerMotion.ensureLayer(shadowContent) {
      shadowLayer.removeAnimation(forKey: "explorer.menu.shadow")
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = Float(0)
      fade.toValue = Float(1)
      fade.duration = ExplorerMotion.reduceMotion ? 0.06 : 0.11
      fade.timingFunction = ExplorerMotion.smoothOutCurve
      shadowLayer.add(fade, forKey: "explorer.menu.shadow")
    }
  }

  private func unhighlight(_ index: Int) {
    guard selected == index, child == nil else { return }
    selected = -1
    hoverPillVisible = false
    ExplorerMotion.animateOpacity(hoverPillLayer, to: 0, animated: true, duration: 0.065)
  }

  private func updateHoverPill(index: Int, pressed: Bool) {
    guard rows.indices.contains(index), rows[index].item.enabled, let surface = surfaceView else { return }
    let target = rows[index].frame.insetBy(dx: hoverInset, dy: 2)
    surface.effectiveAppearance.performAsCurrentDrawingAppearance {
      let color = (pressed ? MenuAppearance.pressed : MenuAppearance.hover).cgColor
      ExplorerMotion.animateBackgroundColor(hoverPillLayer, to: color, animated: hoverPillVisible, duration: 0.065)
    }
    ExplorerMotion.springLayerFrame(
      hoverPillLayer,
      to: target,
      animated: hoverPillVisible,
      stiffness: ExplorerMotion.Spring.crisp.stiffness,
      damping: ExplorerMotion.Spring.crisp.damping,
      maxDuration: 0.115
    )
    ExplorerMotion.animateOpacity(hoverPillLayer, to: 1, animated: !hoverPillVisible, duration: 0.06)
    hoverPillVisible = true
  }

  private func highlight(_ index: Int) {
    guard rows.indices.contains(index), rows[index].item.enabled else { return }
    if selected == index, child != nil { return }
    closeChild()
    selected = index
    rows[index].scrollToVisible(rows[index].bounds)
    for (i, row) in rows.enumerated() { row.highlighted = i == index }
    updateHoverPill(index: index, pressed: false)
    let item = rows[index].item
    if item.hasSubmenu, let owner {
      let rect = panel.convertToScreen(rows[index].convert(rows[index].bounds, to: nil))
      child = ExplorerMenu(items: item.children, at: NSPoint(x: rect.maxX + 5, y: rect.maxY + 5), owner: owner, parent: self)
      rows[index].submenuOpen = true
      child?.panel.orderFront(nil)
      child?.animatePresentation(isSubmenu: true)
      if let load = item.loadChildren {
        loadingChildren = Task { @MainActor [weak self, weak owner] in
          let items = await load()
          guard let self, let owner, !Task.isCancelled, self.selected == index, self.panel.isVisible else { return }
          let focused = self.child?.panel.isKeyWindow == true
          self.child?.close()
          self.child = ExplorerMenu(items: items, at: NSPoint(x: rect.maxX + 5, y: rect.maxY + 5), owner: owner, parent: self)
          if focused { self.child?.panel.makeKeyAndOrderFront(nil); self.child?.highlight(0) } else { self.child?.panel.orderFront(nil) }
        }
      }
    }
  }
  private func activate(_ index: Int) {
    guard rows.indices.contains(index), rows[index].item.enabled else { return }
    let item = rows[index].item
    if item.hasSubmenu { highlight(index); return }
    Self.dismiss(); item.action?()
  }
  private func focusQuickAction(backward: Bool) -> Bool {
    let enabled = quickButtons.filter(\.isEnabled)
    guard !enabled.isEmpty else { return false }
    let step = backward ? -1 : 1
    let current = enabled.firstIndex { $0 === panel.firstResponder } ?? (backward ? 0 : -1)
    closeChild()
    if rows.indices.contains(selected) { rows[selected].highlighted = false }
    selected = -1
    hoverPillVisible = false
    ExplorerMotion.animateOpacity(hoverPillLayer, to: 0, animated: true, duration: 0.06)
    return panel.makeFirstResponder(enabled[(current + step + enabled.count) % enabled.count])
  }
  private func handleKey(_ event: NSEvent) -> Bool {
    if let child, child.panel.isKeyWindow { return child.handleKey(event) }
    switch event.keyCode {
    case 53: Self.dismiss()
    case 48: return focusQuickAction(backward: event.modifierFlags.contains(.shift))
    case 125, 126:
      let delta = event.keyCode == 125 ? 1 : -1
      var index = selected < 0 && delta < 0 ? 0 : selected
      for _ in rows.indices {
        index = (index + delta + rows.count) % rows.count
        if rows[index].item.enabled {
          if panel.firstResponder is MenuQuickAction { panel.makeFirstResponder(panel.initialFirstResponder) }
          highlight(index); break
        }
      }
    case 124: child?.panel.makeKeyAndOrderFront(nil); child?.highlight(0)
    case 123:
      if let parent {
        parent.panel.makeKeyAndOrderFront(nil)
        parent.closeChild()
        if parent.rows.indices.contains(parent.selected) {
          parent.rows[parent.selected].highlighted = true
          parent.updateHoverPill(index: parent.selected, pressed: false)
        }
      } else { Self.dismiss() }
    case 36, 49, 76:
      if let button = panel.firstResponder as? MenuQuickAction, button.isEnabled { button.performClick(nil) }
      else { activate(selected) }
    default: return false
    }
    return true
  }
}

private final class MenuShadowSurface: NSView {
  static let padding: CGFloat = 32
  private static let color = ExplorerPalette.dynamic(0, 0, lightAlpha: 35.0 / 255, darkAlpha: 66.0 / 255)

  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.clear(bounds)
    let caster = bounds.insetBy(dx: Self.padding, dy: Self.padding)
    let hole = CGPath(roundedRect: caster, cornerWidth: 8, cornerHeight: 8, transform: nil)
    context.saveGState()
    context.addRect(bounds); context.addPath(hole); context.clip(using: .evenOdd)
    let displacement = bounds.width + Self.padding
    context.setShadow(offset: CGSize(width: -displacement, height: -8), blur: 16, color: Self.color.cgColor)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.addPath(CGPath(roundedRect: caster.offsetBy(dx: displacement, dy: 0), cornerWidth: 8, cornerHeight: 8, transform: nil))
    context.fillPath()
    context.restoreGState()
  }
}

private final class MenuSurface: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    MenuAppearance.background.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.5, yRadius: 7.5)
    MenuAppearance.border.setStroke()
    outline.lineWidth = 1
    outline.stroke()
  }
}

private final class MenuItemFill: NSView {
  enum State { case normal, highlighted, pressed }
  var state: State = .normal {
    didSet { if state != oldValue { updateFill(animated: true) } }
  }

  func install(behind item: NSView, in container: NSView, horizontalInset: CGFloat = 2) {
    frame = item.frame.insetBy(dx: horizontalInset, dy: 2)
    wantsLayer = true
    layer?.cornerRadius = 4
    container.addSubview(self)
    container.addSubview(item)
    updateFill(animated: false)
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateFill(animated: false)
  }

  private func updateFill(animated: Bool) {
    guard let layer else { return }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      let color: NSColor
      switch state {
      case .normal: color = MenuAppearance.hover.withAlphaComponent(0)
      case .highlighted: color = MenuAppearance.hover
      case .pressed: color = MenuAppearance.pressed
      }
      let previous = (layer.presentation() ?? layer).backgroundColor
      let next = color.cgColor
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer.backgroundColor = next
      layer.removeAnimation(forKey: "backgroundColor")
      if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        let transition = CABasicAnimation(keyPath: "backgroundColor")
        transition.fromValue = previous
        transition.toValue = next
        transition.duration = 0.083
        layer.add(transition, forKey: "backgroundColor")
      }
      CATransaction.commit()
    }
  }
}

private final class MenuQuickAction: NSButton {
  let fill = MenuItemFill()
  private let item: ExplorerMenuItem
  private var hovered = false { didSet { updateFill() } }
  private var pressed = false { didSet { updateFill() } }
  private static let titleY: CGFloat = 9 + 16 + 6
  private static var labelAttributes: [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    return [.font: ExplorerTypography.font(ofSize: MenuLayout.captionFontSize), .paragraphStyle: paragraph]
  }

  static func fittedSize(_ title: String) -> NSSize {
    let attributes = labelAttributes
    let text = title as NSString
    let width = min(120, max(60, ceil(text.size(withAttributes: attributes).width)))
    let label = text.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attributes)
    return NSSize(width: width, height: max(52, titleY + ceil(label.height) + 2))
  }

  init(item: ExplorerMenuItem) {
    self.item = item; super.init(frame: .zero); title = item.title; isEnabled = item.enabled; isBordered = false; target = self; action = #selector(invoke); toolTip = item.title + (item.shortcut.isEmpty ? "" : "（\(item.shortcut)）")
    focusRingType = .none
  }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  @objc private func invoke() { ExplorerMenu.dismiss(); item.action?() }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }
  override func mouseDown(with event: NSEvent) {
    pressed = isEnabled
    super.mouseDown(with: event)
    pressed = false
  }
  private func updateFill() {
    fill.state = !isEnabled ? .normal : pressed ? .pressed : hovered ? .highlighted : .normal
  }
  override func draw(_ dirtyRect: NSRect) {
    if let icon = item.icon { ExplorerIcons.image(icon, size: 16).draw(in: NSRect(x: bounds.midX - 8, y: 9, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.35, respectFlipped: true, hints: nil) }
    var attributes = Self.labelAttributes
    attributes[.foregroundColor] = ExplorerPalette.text.withAlphaComponent(isEnabled ? 1 : 0.35)
    let label = NSRect(x: 0, y: Self.titleY, width: bounds.width, height: bounds.height - Self.titleY)
    (title as NSString).draw(with: label, options: .usesLineFragmentOrigin, attributes: attributes)
    if isEnabled && window?.firstResponder === self && ExplorerFocus.keyboardVisible { drawExplorerFocus(in: bounds) }
  }
}

private final class MenuRow: NSView {
  let item: ExplorerMenuItem
  let fill = MenuItemFill()
  private let menuLayout: MenuLayout
  var hover: (() -> Void)?
  var unhover: (() -> Void)?
  var pressChanged: ((Bool) -> Void)?
  var perform: (() -> Void)?
  var highlighted = false { didSet { updateFill() } }
  var submenuOpen = false { didSet { updateFill() } }
  private var pressed = false {
    didSet {
      if pressed != oldValue { pressChanged?(pressed) }
      updateFill(); needsDisplay = true
    }
  }
  override var isFlipped: Bool { true }
  init(item: ExplorerMenuItem, frame: NSRect, menuLayout: MenuLayout) {
    self.item = item
    self.menuLayout = menuLayout
    super.init(frame: frame)
    setAccessibilityRole(.menuItem)
    setAccessibilityLabel(item.title)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func updateTrackingAreas() {
    super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseEntered(with event: NSEvent) { hover?() }
  override func mouseExited(with event: NSEvent) { highlighted = false; unhover?() }
  override func mouseDown(with event: NSEvent) { pressed = item.enabled }
  override func mouseDragged(with event: NSEvent) { pressed = item.enabled && bounds.contains(convert(event.locationInWindow, from: nil)) }
  override func mouseUp(with event: NSEvent) {
    pressed = false
    if item.enabled && bounds.contains(convert(event.locationInWindow, from: nil)) { perform?() }
  }
  private func updateFill() {
    fill.state = pressed ? .pressed : highlighted || submenuOpen ? .highlighted : .normal
  }
  override func draw(_ dirtyRect: NSRect) {
    let color = ExplorerPalette.text.withAlphaComponent(item.enabled ? 1 : 0.35)
    let secondary = !item.enabled ? MenuAppearance.disabled : pressed ? MenuAppearance.tertiary : MenuAppearance.secondary
    if item.checked == true {
      let markerFrame = menuLayout.selectionMarkFrame(for: item, midY: bounds.midY)
      if item.radio {
        color.setFill()
        NSBezierPath(ovalIn: markerFrame).fill()
      } else {
        ExplorerIcons.image("check", size: markerFrame.width, color: color).draw(in: markerFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      }
    }
    if !item.showsSelectionInIconColumn {
      let iconSize = MenuLayout.iconSize
      let iconFrame = NSRect(x: menuLayout.iconX, y: bounds.midY - iconSize / 2, width: iconSize, height: iconSize)
      if let icon = item.icon { ExplorerIcons.image(icon, size: iconSize, color: color).draw(in: iconFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
      if let image = item.applicationImage { image.draw(in: iconFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
    }
    let font = ExplorerTypography.font()
    let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
    let line = ceil(font.ascender - font.descender)
    let titleX = menuLayout.titleX
    let trailing = menuLayout.trailingWidth(for: item)
    (item.title as NSString).draw(in: NSRect(x: titleX, y: bounds.midY - line / 2, width: max(0, bounds.width - titleX - trailing), height: line + 2), withAttributes: attrs)
    if item.hasSubmenu {
      let arrowFrame = NSRect(x: bounds.width - 24, y: bounds.midY - 6, width: 12, height: 12)
      ExplorerIcons.image("chevronRight", size: 12, color: secondary).draw(in: arrowFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    if !item.shortcut.isEmpty {
      let font = menuLayout.shortcutFont
      let x = bounds.width - trailing + 24
      let y = bounds.midY - ceil(font.ascender - font.descender) / 2
      (item.shortcut as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: secondary])
    }
  }
}
