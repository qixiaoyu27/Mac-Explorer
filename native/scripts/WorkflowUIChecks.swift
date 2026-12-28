import AppKit
import ExplorerCore

private final class WorkflowPointerWindow: NSWindow {
  var pointerIsActive = false
  var pointer = NSPoint(x: -1000, y: -1000)
  override var isKeyWindow: Bool { pointerIsActive || super.isKeyWindow }
  override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
}

@MainActor
enum NativeWorkflowChecks {
  static func run(output: URL) async throws -> [String] {
    let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("explorer-workflow-" + UUID().uuidString)
    let folder = root.appendingPathComponent("Folder")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    for index in 0..<90 { try Data("original-\(index)".utf8).write(to: root.appendingPathComponent(String(format: "File %03d", index) + (index % 2 == 0 ? ".txt" : ".md"))) }
    let suite = "local.macexplorer.workflow." + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
    defaults.set(false, forKey: "versionControl")
    ExplorerTypography.configure(defaults)
    ExplorerMotion.configure(defaults)
    let browser = BrowserController(initial: root, defaults: defaults); browser.home = root
    browser.filePasteboard = NSPasteboard(name: .init(suite))
    let window = WorkflowPointerWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 740), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentViewController = browser; browser.reload()
    defer { browser.stopObserving(); browser.filePasteboard.releaseGlobally(); window.close(); defaults.removePersistentDomain(forName: suite); ExplorerTypography.baseSize = 13; ExplorerMotion.animationsEnabled = true; try? fm.removeItem(at: root) }
    var checks: [String] = []
    func check(_ value: Bool, _ text: String) throws { guard value else { throw NativeSmoke.Failure(description: text) }; checks.append(text); print("PASS workflow: " + text) }
    func until(_ condition: () -> Bool) async throws {
      let deadline = Date().addingTimeInterval(12)
      while !condition() { guard Date() < deadline else { throw NativeSmoke.Failure(description: "Workflow timed out") }; try await Task.sleep(nanoseconds: 20_000_000) }
      window.contentView?.layoutSubtreeIfNeeded(); browser.collection.layoutSubtreeIfNeeded()
    }
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    func checkSelectionAlignment(_ field: NSTextField, _ editor: NSTextView, context: String) throws {
      guard let layout = editor.layoutManager, let container = editor.textContainer else {
        throw NativeSmoke.Failure(description: "\(context): missing text layout")
      }
      layout.ensureLayout(for: container)
      let glyphs = layout.glyphRange(forCharacterRange: editor.selectedRange(), actualCharacterRange: nil)
      let line = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        .offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
      let fieldLine = field.convert(line, from: editor)
      try check(abs(fieldLine.midY - field.bounds.midY) <= 1, "\(context): selection is vertically centered (line: \(fieldLine), field: \(field.bounds))")
    }
    try await until { !browser.loading && browser.entries.count == 91 }
    let ordinaryCheck = MenuLayout([ExplorerMenuItem(title: "Check", checked: true)])
    let ordinaryRadio = MenuLayout([ExplorerMenuItem(title: "Radio", checked: true, radio: true)])
    try check(ordinaryCheck.titleX == 35 && ordinaryRadio.titleX == 28,
              "Check-only and radio-only menus place text at x=35 and x=28 respectively")
    let detailsTitle = NL("详细信息窗格"), previewTitle = NL("预览窗格")
    let closedLayout = MenuLayout(browser.viewMenu())
    for (command, expectedSelection) in [(detailsTitle, [detailsTitle]), (previewTitle, [previewTitle]), (previewTitle, [])] {
      guard let action = browser.viewMenu().first(where: { $0.title == command })?.action else {
        throw NativeSmoke.Failure(description: "Missing View menu command: \(command)")
      }
      action()
      let menu = browser.viewMenu()
      let panes = menu.filter { $0.title == detailsTitle || $0.title == previewTitle }
      let layout = MenuLayout(menu)
      try check(panes.count == 2 && panes.allSatisfy(\.radio) && panes.filter { $0.checked == true }.map(\.title) == expectedSelection,
                "View menu pane selection matches \(expectedSelection)")
      try check(layout.iconX == closedLayout.iconX && layout.titleX == closedLayout.titleX,
                "View menu icons and titles stay aligned for pane selection \(expectedSelection)")
    }
    do {
      let savedOptions = (browser.navigationPane, browser.compact, browser.checkboxes, browser.extensions, browser.showHidden)
      defer { (browser.navigationPane, browser.compact, browser.checkboxes, browser.extensions, browser.showHidden) = savedOptions }
      (browser.navigationPane, browser.compact, browser.checkboxes, browser.extensions, browser.showHidden) = (false, false, false, false, false)
      func showOptions() -> [ExplorerMenuItem] { browser.viewMenu().first { $0.title == NL("显示") }?.children ?? [] }
      let allOff = showOptions()
      try check(allOff.count == 5 && allOff.allSatisfy { $0.checked == false }, "Show submenu starts with five unchecked toggles")
      let baseline = MenuLayout(allOff)
      for enabled in [true, false] {
        browser.extensions = enabled
        let options = showOptions()
        let layout = MenuLayout(options)
        try check(options.first { $0.title == NL("文件扩展名") }?.checked == enabled
                  && layout.iconX == baseline.iconX && layout.titleX == baseline.titleX,
                  "Show submenu keeps its columns when file extensions are \(enabled)")
      }
    }
    do {
      let savedOrder = browser.ascending
      defer { browser.ascending = savedOrder }
      for ascending in [true, false] {
        browser.ascending = ascending
        let menu = browser.sortMenu()
        let directions = menu.filter { [NL("递增"), NL("递减")].contains($0.title) }
        try check(directions.count == 2 && directions.allSatisfy(\.radio)
                  && directions.filter { $0.checked == true }.map(\.title) == [ascending ? NL("递增") : NL("递减")]
                  && menu.first { $0.title == NL("文件夹优先") }?.radio == false,
                  "Sort direction uses mutually exclusive radio marks with ascending \(ascending)")
      }
    }
    let hiddenOff = MenuLayout(browser.contextItems())
    browser.showHidden = true
    let hiddenOnItems = browser.contextItems()
    browser.showHidden = false
    let hiddenOn = MenuLayout(hiddenOnItems)
    try check(hiddenOff.iconX == 12 && hiddenOff.titleX == 39 && hiddenOn.iconX == 12 && hiddenOn.titleX == 39
              && MenuLayout.iconSize == 16 && hiddenOn.fittedWidth() == hiddenOff.fittedWidth(),
              "File background context keeps a 16-point icon at x=12 and text at x=39 with hidden items on or off")
    guard let hiddenItem = hiddenOnItems.first(where: { $0.title == NL("隐藏的项目") }) else {
      throw NativeSmoke.Failure(description: "Missing hidden-items command in the file background context menu")
    }
    try check(hiddenItem.showsSelectionInIconColumn && hiddenOn.selectionMarkFrame(for: hiddenItem, midY: 16).midX == 20,
              "Hidden-items checkmark is centered in the existing icon column")
    let breadcrumbs = browser.addressBar.breadcrumbBar
    let volume = URL(fileURLWithPath: "/Volumes/Test Drive", isDirectory: true)
    let rootDropdown = breadcrumbs.dropdownItems([("Test Drive", volume)], directory: nil)
    let rootDropdownLayout = MenuLayout(rootDropdown)
    try check(rootDropdown.contains { $0.title == "Test Drive" && $0.icon == "drive" }
              && rootDropdown.allSatisfy { $0.checked == nil }
              && rootDropdownLayout.iconX == 12 && rootDropdownLayout.titleX == 39,
              "Breadcrumb root dropdown has no selection column")
    let childDropdown = breadcrumbs.dropdownItems([("Folder", folder)], directory: root)
    let childDropdownLayout = MenuLayout(childDropdown)
    try check(childDropdown.count == 1 && childDropdown[0].checked == nil
              && childDropdownLayout.iconX == 12 && childDropdownLayout.titleX == 39,
              "Breadcrumb child dropdown has no selection column when no entry is on the current path")
    let parent = root.deletingLastPathComponent()
    let sibling = parent.appendingPathComponent("Other Folder", isDirectory: true)
    let parentDropdown = breadcrumbs.dropdownItems([("Current Folder", root), ("Other Folder", sibling)], directory: parent)
    try check(parentDropdown.map(\.checked) == [true, nil] && MenuLayout(parentDropdown).iconX == 35,
              "Breadcrumb ancestor dropdown reserves a selection column and marks only the current path")
    let addressMenu = breadcrumbs.contextMenuItems()
    try check(addressMenu.map(\.title) == [NL("复制地址"), NL("将地址复制为文本"), NL("编辑地址"), NL("删除历史记录")]
              && addressMenu.allSatisfy { $0.icon == nil && $0.applicationImage == nil && $0.checked == nil && !$0.radio && !$0.divider },
              "The address context menu contains four consecutive text commands")
    let addressLayout = MenuLayout(addressMenu, style: .addressContext)
    let addressRowX = MenuLayout.panelInset + addressLayout.rowInset
    try check(addressRowX == 5 && addressLayout.highlightInset == 0 && addressRowX + addressLayout.titleX == 16,
              "Address context row and highlight start at x=5 and text at x=16 from the panel edge")
    let sidebarRow = ExplorerSidebarRow(title: "Folder", icon: "folder") {}
    sidebarRow.selected = true
    for height: CGFloat in [32, 36, 40] {
      sidebarRow.frame.size.height = height
      guard let bitmap = sidebarRow.bitmapImageRepForCachingDisplay(in: sidebarRow.bounds) else {
        throw NativeSmoke.Failure(description: "Cannot render sidebar selection")
      }
      sidebarRow.cacheDisplay(in: sidebarRow.bounds, to: bitmap)
      let x = Int(1.5 * CGFloat(bitmap.pixelsWide) / sidebarRow.bounds.width)
      let middle = bitmap.pixelsHigh / 2
      let indicatorColor = bitmap.colorAt(x: x, y: middle)
      let indicatorPixels = (0..<bitmap.pixelsHigh).filter { bitmap.colorAt(x: x, y: $0) == indicatorColor }
      let center = CGFloat((indicatorPixels.first ?? 0) + (indicatorPixels.last ?? 0) + 1) / 2
      let renderedHeight = CGFloat(indicatorPixels.count) * height / CGFloat(bitmap.pixelsHigh)
      try check(abs(center - CGFloat(bitmap.pixelsHigh) / 2) <= 0.5 && abs(renderedHeight - 17) <= 1,
                "Sidebar selection indicator is centered in the \(Int(height))-point row")
    }
    try check(browser.groupMode == .none && browser.displayRows.count == browser.entries.count, "Grouping starts disabled")
    try check(browser.viewMenu().contains { $0.title == NL("分组依据") } && !browser.sortMenu().contains { $0.title == NL("分组依据") }, "Grouping is offered in View")
    func typeKey(_ text: String, _ code: UInt16, _ time: TimeInterval, flags: NSEvent.ModifierFlags = []) -> Bool {
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: time,
        windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
        isARepeat: false, keyCode: code)!
      return browser.handleKey(event) == nil
    }
    try Data("hidden".utf8).write(to: root.appendingPathComponent(".hidden-item"))
    browser.showHidden = false; browser.reload(); try await until { !browser.loading }
    browser.setView(.details); window.contentView?.layoutSubtreeIfNeeded(); window.makeFirstResponder(browser.content)
    try check(typeKey(".", 47, 16), "A period starts hidden-item selection")
    try await until { browser.showHidden && browser.selectedEntries().first?.name == ".hidden-item" }
    try check(browser.showHidden && browser.selectedEntries().first?.name == ".hidden-item", "A period reveals and selects hidden items")
    browser.selectedPaths = []; browser.showHidden = false; browser.reload(); try await until { !browser.loading }
    for layout in [ExplorerLayoutMode.details, .icons, .list, .tiles, .content] {
      browser.setView(layout, size: 64); browser.setGrouping(.kind); window.contentView?.layoutSubtreeIfNeeded()
      let pane: NSView = layout == .details ? browser.table : browser.collection
      window.makeFirstResponder(browser.content)
      let names = browser.displayRows.compactMap { $0.entry.map { browser.entries[$0].name } }
      func selectedName() -> String? { browser.selectedEntries().first?.name }
      try check(typeKey("F", 3, 10, flags: .shift) && selectedName() == names[0] && browser.selectedEntries().count == 1,
                "\(layout): typing selects the first visible match")
      try check(typeKey("\t", 48, 10.2) && selectedName() == names[1], "\(layout): Tab cycles through matches")
      try check(typeKey("o", 31, 10.4) && selectedName() == "Folder", "\(layout): a longer prefix narrows selection")
      try check(typeKey("\t", 48, 10.6) && selectedName() == "Folder", "\(layout): Tab wraps within the prefix")
      try check(!typeKey("\t", 48, 12) && typeKey("f", 3, 12.1) && selectedName() == names[0],
                "\(layout): timeout restores Tab and starts a new prefix")
      try check(typeKey("z", 6, 12.2) && selectedName() == names[0] && !typeKey("\t", 48, 12.3),
                "\(layout): a miss preserves selection and releases Tab")
      window.makeFirstResponder(nil)
      try check(!typeKey("o", 31, 12.4), "\(layout): typing outside the file pane is ignored")
      try check(browser.displayRows.compactMap(\.entry).count == 91, "\(layout): grouping retains every file")
      for row in browser.displayRows.indices {
        if let index = browser.entryIndex(at: row) {
          let writer = layout == .details ? browser.tableView(browser.table, pasteboardWriterForRow: row) : browser.collectionView(browser.collection, pasteboardWriterForItemAt: IndexPath(item: row, section: 0))
          guard (writer as? NSURL)?.path == browser.entries[index].url.path else { throw NativeSmoke.Failure(description: "Grouped drag maps to wrong file") }
          if layout != .details, let attrs = browser.collectionLayout.layoutAttributesForItem(at: IndexPath(item: row, section: 0)) {
            let hit = browser.collectionLayout.layoutAttributesForDropTarget(at: NSPoint(x: attrs.frame.midX, y: attrs.frame.midY))
            guard hit?.indexPath?.item == row else { throw NativeSmoke.Failure(description: "Grouped drop maps to wrong file") }
          }
        } else { try check(browser.tableView(browser.table, pasteboardWriterForRow: row) == nil, "\(layout): headers cannot be dragged as files") }
      }
      let row = browser.displayRows.firstIndex { $0.group != nil }!
      let group = browser.groups[browser.groupIndex(at: row)!]
      let groupPaths = Set(group.entries.map(\.id))
      browser.selectedPaths = groupPaths; browser.toggleGroup(at: row)
      let visibleSelectionCount = layout == .details ? browser.table.selectedRowIndexes.count : browser.collection.selectionIndexPaths.count
      try check(browser.selectedPaths == groupPaths && visibleSelectionCount == 0 &&
                browser.displayRows.compactMap(\.entry).count == 91 - group.entries.count, "\(layout): collapse preserves selection and removes hidden rows from the view")
      window.makeFirstResponder(pane)
      let visibleNames = browser.displayRows.compactMap { $0.entry.map { browser.entries[$0].name } }
      try check(typeKey("f", 3, 14) && selectedName() == visibleNames.first && browser.selectedPaths.isDisjoint(with: groupPaths),
                "\(layout): typing skips collapsed matches and group headers")
      browser.selectAllFiles()
      try check(browser.selectedEntries().count == 91, "\(layout): Select All includes collapsed items")
      browser.toggleGroup(at: row)
    }
    ExplorerFocus.keyboardVisible = false
    browser.checkboxes = true; browser.setView(.details); browser.setGrouping(.none); window.contentView?.layoutSubtreeIfNeeded()
    let nameColumn = browser.table.column(withIdentifier: .init("name"))
    func nameCell(_ row: Int) -> NameCell { browser.table.view(atColumn: nameColumn, row: row, makeIfNecessary: true) as! NameCell }
    func checkboxMatches(_ row: Int) -> Bool { nameCell(row).checkbox.state == (browser.table.selectedRowIndexes.contains(row) ? .on : .off) }
    browser.table.selectRowIndexes([0], byExtendingSelection: false); window.contentView?.layoutSubtreeIfNeeded()
    try check(checkboxMatches(0) && !nameCell(0).checkbox.isHidden, "Selecting a Details row immediately checks and reveals its checkbox")
    browser.table.selectRowIndexes([1], byExtendingSelection: true)
    try check(checkboxMatches(0) && checkboxMatches(1), "Adding a row to the selection checks both boxes")
    browser.table.selectRowIndexes([2], byExtendingSelection: false)
    try check((0...2).allSatisfy(checkboxMatches), "Selecting another row clears the previous checkboxes")
    browser.table.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125)!)
    try check(browser.table.selectedRowIndexes == [2, 3] && (0...3).allSatisfy(checkboxMatches), "Keyboard range selection keeps checkboxes synchronized")
    browser.table.deselectAll(nil)
    try check((0...3).allSatisfy(checkboxMatches), "Clearing the selection unchecks all visible rows")
    let firstID = browser.entries[browser.entryIndex(at: 0)!].id
    let secondID = browser.entries[browser.entryIndex(at: 1)!].id
    nameCell(0).checkbox.performClick(nil); window.contentView?.layoutSubtreeIfNeeded()
    try check(browser.selectedPaths == [firstID] && checkboxMatches(0), "Clicking a checkbox selects its row")
    nameCell(1).checkbox.performClick(nil); window.contentView?.layoutSubtreeIfNeeded()
    try check(browser.selectedPaths == [firstID, secondID] && checkboxMatches(0) && checkboxMatches(1), "Clicking another checkbox preserves existing selections")
    nameCell(0).checkbox.performClick(nil); window.contentView?.layoutSubtreeIfNeeded()
    try check(browser.selectedPaths == [secondID] && checkboxMatches(0) && checkboxMatches(1), "Unchecking one box clears only its row")
    browser.table.scrollRowToVisible(80); window.contentView?.layoutSubtreeIfNeeded()
    browser.table.scrollRowToVisible(0); window.contentView?.layoutSubtreeIfNeeded()
    try check(checkboxMatches(0) && checkboxMatches(1), "Recreated rows retain the correct checkbox selection")
    let hoverSelection = browser.selectedPaths
    window.pointerIsActive = true
    let hoverEvent = NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
    let firstRow = browser.table.rowView(atRow: 2, makeIfNecessary: true) as! FileRowView
    let rowFrame = browser.table.rect(ofRow: 2)
    window.pointer = browser.table.convert(NSPoint(x: rowFrame.minX + 100, y: rowFrame.midY), to: nil)
    firstRow.mouseEntered(with: hoverEvent)
    try check(firstRow.hovered, "The row under the pointer receives a hover background")
    let tableOrigin = browser.fileScroll.contentView.bounds.origin
    for offset: CGFloat in [8, 16, 3, 0] {
      browser.fileScroll.contentView.scroll(to: NSPoint(x: tableOrigin.x, y: tableOrigin.y + offset * browser.table.rowHeight))
      browser.fileScroll.reflectScrolledClipView(browser.fileScroll.contentView); window.contentView?.layoutSubtreeIfNeeded()
      let visible = browser.table.rows(in: browser.table.visibleRect)
      let rows = (visible.location..<NSMaxRange(visible)).compactMap { browser.table.rowView(atRow: $0, makeIfNecessary: true) as? FileRowView }
      firstRow.updateTrackingAreas(); rows.forEach { $0.updateTrackingAreas() }
      let target = browser.table.row(at: browser.table.convert(window.pointer, from: nil))
      let targetView = browser.table.rowView(atRow: target, makeIfNecessary: false)
      let hovered = rows.filter(\.hovered)
      try check(hovered.count == 1 && hovered.first === targetView && firstRow.hovered == (firstRow === targetView), "Details scroll offset \(offset): only the row currently under the stationary pointer stays hovered")
    }
    let originalSize = window.contentView!.bounds.size
    window.setContentSize(NSSize(width: 900, height: 500))
    for mode in [ExplorerLayoutMode.icons, .list, .tiles, .content] {
      browser.setView(mode, size: 64); window.contentView?.layoutSubtreeIfNeeded()
      let clip = browser.fileScroll.contentView
      clip.scroll(to: .zero); browser.fileScroll.reflectScrolledClipView(clip); browser.collection.layoutSubtreeIfNeeded()
      let firstPath = browser.collection.indexPathsForVisibleItems().min { $0.item < $1.item }!
      let first = browser.collection.item(at: firstPath)!.view as! ItemSurface
      window.pointer = first.convert(NSPoint(x: first.bounds.midX, y: first.bounds.midY), to: nil)
      first.mouseEntered(with: hoverEvent)
      try check(first.hovered, "\(mode): the item under the pointer receives a hover background")
      let extent = mode == .list ? browser.collection.bounds.width - clip.bounds.width : browser.collection.bounds.height - clip.bounds.height
      try check(extent > 0, "\(mode): the hover fixture genuinely scrolls")
      for fraction: CGFloat in [0.35, 0.75, 0.15, 0] {
        clip.scroll(to: mode == .list ? NSPoint(x: extent * fraction, y: 0) : NSPoint(x: 0, y: extent * fraction))
        browser.fileScroll.reflectScrolledClipView(clip); browser.collection.layoutSubtreeIfNeeded()
        let surfaces = browser.collection.visibleItems().map(\.view).compactMap { $0 as? ItemSurface }
        first.updateTrackingAreas(); surfaces.forEach { $0.updateTrackingAreas() }
        let targetPath = browser.collection.indexPathForItem(at: browser.collection.convert(window.pointer, from: nil))
        let target = targetPath.flatMap { browser.collection.item(at: $0)?.view }
        let hovered = surfaces.filter(\.hovered)
        try check(target == nil ? hovered.isEmpty : hovered.count == 1 && hovered.first === target, "\(mode) scroll fraction \(fraction): recycled items do not retain hover backgrounds [target=\(String(describing: targetPath)), hovered=\(hovered.count)]")
        let trackingTargets = surfaces.filter { surface in
          surface.trackingAreas.contains { area in
            let rect = area.options.contains(.inVisibleRect) ? surface.visibleRect : area.rect
            return rect.contains(surface.convert(window.pointer, from: nil))
          }
        }
        try check(target == nil ? trackingTargets.isEmpty : trackingTargets.count == 1 && trackingTargets.first === target, "\(mode) scroll fraction \(fraction): mouse tracking areas cover only the current file")
      }
      window.pointer = NSPoint(x: -1000, y: -1000)
      let surfaces = browser.collection.visibleItems().map(\.view).compactMap { $0 as? ItemSurface }
      surfaces.forEach { $0.updateTrackingAreas() }
      try check(!surfaces.contains(where: \.hovered), "\(mode): leaving the file area clears every hover background")
    }
    window.setContentSize(originalSize)
    window.pointerIsActive = false
    try check(browser.selectedPaths == hoverSelection, "Scrolling and hover tracking preserve the selected files")
    browser.setView(.details)
    browser.setGrouping(.modified)
    let selected = browser.entries.last!.id
    browser.selectedPaths = [selected]; browser.updateMode(persist: false)
    browser.fileScroll.contentView.scroll(to: NSPoint(x: 0, y: 1200)); browser.fileScroll.reflectScrolledClipView(browser.fileScroll.contentView)
    let originalOffset = browser.fileScroll.contentView.bounds.origin
    browser.openTab(at: folder); try await until { !browser.loading && browser.directory.path == folder.path }
    try check(browser.groupMode == .none, "A different folder retains its independent grouping preference")
    browser.closeTab(); try await until { !browser.loading && browser.directory.path == root.path }
    try check(browser.groupMode == .modified && browser.selectedPaths == [selected] && abs(browser.fileScroll.contentView.bounds.origin.y - originalOffset.y) < 2, "Returning to a grouped tab restores its scroll and selection; mode=\(browser.groupMode), selection=\(browser.selectedPaths), before=\(originalOffset), after=\(browser.fileScroll.contentView.bounds.origin)")
    for mode in [ExplorerLayoutMode.details, .icons] {
      browser.setView(mode)
      let fileView = browser.fileScroll.documentView
      var renamed = false, opened = false
      let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
      let open = browser.itemActionsManager.openSelection
      browser.itemActionsManager.openSelection = { opened = true }
      defer { browser.itemActionsManager.openSelection = open }
      if let table = fileView as? FileTableView { let rename = table.renameSelection; table.renameSelection = { renamed = true }; table.keyDown(with: key); table.renameSelection = rename }
      if let collection = fileView as? FileCollectionView { let rename = collection.renameSelection; collection.renameSelection = { renamed = true }; collection.keyDown(with: key); collection.renameSelection = rename }
      try check(renamed && !opened, "Return retains the existing rename action")
    }
    let filenameFixtures = ["数字员工平台需求说明.docx", "Codex 实施文档与数字员工平台系统运行流程和配置说明（修订版）.md", String(repeating: "LongFileName", count: 6) + ".txt"]
    for name in filenameFixtures { try Data("filename fixture".utf8).write(to: folder.appendingPathComponent(name)) }
    browser.openTab(at: folder); try await until { !browser.loading && browser.entries.count == filenameFixtures.count }
    browser.extensions = true; browser.setView(.icons, size: 64)
    for name in filenameFixtures {
      let row = browser.displayRows.firstIndex { $0.entry.map { browser.entries[$0].name == name } == true }!
      let path = IndexPath(item: row, section: 0)
      browser.collection.scrollToItems(at: [path], scrollPosition: .top); browser.collection.layoutSubtreeIfNeeded()
      let frames = browser.displayRows.indices.compactMap { browser.collectionLayout.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame }
      browser.collection.selectionIndexPaths = [path]
      browser.collectionView(browser.collection, didSelectItemsAt: [path]); browser.collection.layoutSubtreeIfNeeded()
      guard let item = browser.collection.item(at: path) as? IconItem else { throw NativeSmoke.Failure(description: "Missing filename fixture") }
      let field = item.nameLabel
      try check(field.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width, height: 10_000)).height > ExplorerTypography.lineHeight, "Icon filenames render across multiple lines: \(name)")
      let expanded = browser.collection.subviews.compactMap { $0 as? NativeExpandedNameView }
      let fullText = NSTextField(labelWithString: name)
      fullText.font = field.font; fullText.maximumNumberOfLines = 0; fullText.lineBreakMode = .byWordWrapping
      let fullHeight = fullText.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width - 4, height: 10_000)).height
      if fullHeight > field.bounds.height {
        guard let overlay = expanded.first, let text = descendants(overlay).compactMap({ $0 as? NSTextField }).first else { throw NativeSmoke.Failure(description: "Single click did not expand the complete filename") }
        overlay.layoutSubtreeIfNeeded()
        let renderedHeight = text.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: text.bounds.width, height: 10_000)).height
        try check(expanded.count == 1 && text.stringValue == name && renderedHeight <= text.bounds.height, "Selection displays the complete filename within its expanded label [count=\(expanded.count), name=\(text.stringValue), height=\(renderedHeight), available=\(text.bounds.height)]")
        try check(overlay.frame.width == item.view.bounds.width, "Expanded selection keeps the icon card width")
        try check(frames == browser.displayRows.indices.compactMap { browser.collectionLayout.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame }, "Filename expansion preserves the icon grid")
        let point = overlay.convert(NSPoint(x: overlay.bounds.midX, y: overlay.bounds.maxY - 2), to: browser.collection)
        try check(browser.collection.hitTest(point) !== overlay, "Expanded text does not intercept file selection")
        if name.hasPrefix("Codex"), let bitmap = window.contentView?.bitmapImageRepForCachingDisplay(in: window.contentView!.bounds) {
          window.contentView!.cacheDisplay(in: window.contentView!.bounds, to: bitmap)
          try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("workflow-selected-filename.png"))
        }
      } else {
        try check(expanded.isEmpty, "A filename fitting in two lines needs no expansion")
      }
      browser.executeAction("rename")
      guard let editor = field.currentEditor() as? NSTextView else { throw NativeSmoke.Failure(description: "Missing filename editor") }
      let stem = (name as NSString).deletingPathExtension
      try check(editor.selectedRange() == NSRange(location: 0, length: (stem as NSString).length), "Inline rename selects the filename stem and preserves the extension")
      try checkSelectionAlignment(field, editor, context: "Icon rename")
      try check(!browser.collection.subviews.contains { $0 is NativeExpandedNameView }, "Inline rename removes expanded text")
      _ = browser.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
      browser.collection.layoutSubtreeIfNeeded()
      try check(fm.fileExists(atPath: folder.appendingPathComponent(name).path), "Cancelling inline rename preserves the original filename")
    }
    browser.collection.deselectAll(nil); browser.collection.layoutSubtreeIfNeeded()
    try check(!browser.collection.subviews.contains { $0 is NativeExpandedNameView }, "Deselecting collapses the complete filename")
    browser.closeTab(); try await until { !browser.loading && browser.directory.path == root.path }
    browser.setGrouping(.none)
    browser.setView(.details)
    let detailEntry = browser.entries.first { !$0.isDirectory }!
    browser.selectedPaths = [detailEntry.id]
    browser.executeAction("rename")
    let detailRow = browser.displayRows.firstIndex { $0.entry.map { browser.entries[$0].id == detailEntry.id } == true }!
    guard let cell = browser.table.view(atColumn: nameColumn, row: detailRow, makeIfNecessary: false) as? NameCell,
          let detailEditor = cell.nameLabel.currentEditor() as? NSTextView else {
      throw NativeSmoke.Failure(description: "Missing Details rename editor")
    }
    try checkSelectionAlignment(cell.nameLabel, detailEditor, context: "Details rename")
    let leading = cell.convert(detailEditor.bounds, from: detailEditor).minX
    try check(abs(leading - (cell.icon.frame.maxX + 9)) < 0.5, "Details rename preserves the filename leading edge")
    _ = browser.control(cell.nameLabel, textView: detailEditor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
    let sources = Array(browser.entries.filter { !$0.isDirectory }.prefix(2)).map(\.url)
    let form = EDBatchRenameForm(sources: sources)
    form.frame = NSRect(x: 0, y: 0, width: 720, height: 700)
    let inputHost = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 700))
    inputHost.addSubview(form)
    let inputWindow = NSWindow(contentRect: inputHost.bounds, styleMask: [.titled], backing: .buffered, defer: false)
    inputWindow.isReleasedWhenClosed = false
    inputWindow.contentView = inputHost
    defer { inputWindow.close() }
    form.layoutSubtreeIfNeeded()
    form.sourceName.selectText(nil)
    guard let ruleEditor = form.sourceName.currentEditor() as? NSTextView else { throw NativeSmoke.Failure(description: "Missing batch rename editor") }
    try checkSelectionAlignment(form.sourceName, ruleEditor, context: "Batch rename")
    inputWindow.makeFirstResponder(nil)
    for size in [10, 13, 24] {
      ExplorerTypography.baseSize = CGFloat(size)
      let identity = EDPropertyIdentity(title: "工作区 workspace", icon: nil, editable: true)
      identity.frame = NSRect(x: 0, y: 0, width: 400, height: 61)
      inputHost.addSubview(identity)
      identity.layoutSubtreeIfNeeded()
      identity.name.selectText(nil)
      guard let editor = identity.name.currentEditor() as? NSTextView else { throw NativeSmoke.Failure(description: "Missing properties name editor") }
      try checkSelectionAlignment(identity.name, editor, context: "Properties name at \(size) pt")
      inputWindow.makeFirstResponder(nil)
      identity.removeFromSuperview()
    }
    ExplorerTypography.configure(defaults)
    try check(!form.isValid, "Batch editor disables empty rules")
    form.prefix.stringValue = "New-"; form.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: form.prefix)); form.layoutSubtreeIfNeeded()
    try check(form.isValid && descendants(form).compactMap { ($0 as? NSTextField)?.stringValue }.contains { $0.contains(" → New-") }, "Batch editor previews source and destination names")
    form.prefix.stringValue = "bad/"; form.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: form.prefix))
    try check(!form.isValid, "Invalid names are rejected before submission")
    form.prefix.stringValue = "New-"; form.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: form.prefix))
    browser.runAsyncOperation { FileActions.batchRename(sources, options: BatchRenameOptions(prefix: "New-")) }
    try await until { !browser.busy && !browser.loading }
    browser.undoFiles(); try await until { !browser.busy && !browser.loading }
    try check(sources.allSatisfy { fm.fileExists(atPath: $0.path) }, "One UI undo restores the batch")
    browser.redoFiles(); try await until { !browser.busy && !browser.loading }
    try check(sources.allSatisfy { fm.fileExists(atPath: $0.deletingLastPathComponent().appendingPathComponent("New-" + $0.lastPathComponent).path) }, "One UI redo reapplies the batch")
    defaults.set("custom", forKey: NativeStartLocation.preferenceKey); defaults.set(folder.path, forKey: NativeStartLocation.customPathKey)
    browser.newTab(); try await until { !browser.loading }
    try check(browser.directory.path == folder.path, "New tabs use the custom startup folder")
    try NativeSessions.save([NativeSavedWindow(locations: [root.absoluteString, "explorer://computer"], frame: "")], to: defaults)
    browser.restoreLocations(NativeSessions.load(defaults)[0].locations)
    try check(browser.tabs.contains { $0.directory.absoluteString == "explorer://computer" }, "Custom startup does not suppress saved-session locations")
    var attempted: [String] = []
    browser.reconnectServer = { attempted.append($0); return nil }
    browser.rememberServer("smb://server/share"); browser.rememberServer("smb://user:password@server/private")
    browser.reconnectSavedServers(); await Task.yield()
    try check(attempted.isEmpty && defaults.stringArray(forKey: "recentSMBServers") == ["smb://server/share"], "Reconnect defaults off and never stores credentials")
    defaults.set(true, forKey: "autoReconnectSMB"); browser.reconnectSavedServers(); try await until { attempted.count == 1 }
    try check(attempted == ["smb://server/share"], "Opt-in reconnect uses the validated successful endpoint")
    for size in [24, 10, 24, 13] {
      defaults.set(size, forKey: ExplorerTypography.preferenceKey)
      NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
      try await until { ExplorerTypography.baseSize == CGFloat(size) && !browser.loading }
      browser.setView(.details); window.contentView?.layoutSubtreeIfNeeded()
      let cell = NameCell(frame: NSRect(x: 0, y: 0, width: 400, height: browser.table.rowHeight)); cell.configure(browser.entries.first ?? FileEntry(url: root, name: "Fixture", isDirectory: true, isSymbolicLink: false, isPackage: false, size: 0, modified: nil, isHidden: false)); cell.layoutSubtreeIfNeeded()
      try check(cell.nameLabel.font?.pointSize == CGFloat(size) && cell.bounds.contains(cell.nameLabel.frame), "\(size) pt: repeated changes preserve font size and fit the file row")
      try check(cell.nameLabel.font == NSFont.systemFont(ofSize: CGFloat(size)) && ExplorerTypography.font(weight: .regular) == NSFont.systemFont(ofSize: CGFloat(size)), "\(size) pt: file labels use the standard system font weight")
      browser.setView(.icons, size: 64); browser.collection.layoutSubtreeIfNeeded()
      let settings = EDSettingsBody(theme: "light", toolbar: [], shortcutRows: [], onTheme: { _ in }, onToolbar: nil, onShortcut: nil, shortcutDefaults: [:], folderDefaults: [:], onFolderDefaults: nil, onResetFolders: nil)
      settings.browser = browser; settings.openTab(EDSettingsBody.Tab.general.rawValue); settings.frame = NSRect(x: 0, y: 0, width: 850, height: 600); settings.layoutSubtreeIfNeeded()
      let generalControls = descendants(settings).compactMap { $0 as? NSButton }
      try check(settings.tabs.map(\.title) == [NL("常规"), NL("外观"), NL("工具栏"), NL("快捷键"), NL("系统与网络"), NL("关于")] && generalControls.contains { $0.accessibilityLabel() == NL("默认打开") } && generalControls.contains { $0.accessibilityLabel() == NL("界面语言") } && generalControls.contains { $0.accessibilityLabel() == NL("搜索模式") } && !generalControls.contains { $0.title == NL("日常精简") }, "\(size) pt: General settings retain startup, language and search controls across six tabs")
      settings.openTab(EDSettingsBody.Tab.appearance.rawValue); settings.layoutSubtreeIfNeeded()
      let appearanceControls = descendants(settings).compactMap { $0 as? NSButton }
      try check(appearanceControls.contains { $0.title == NL("浅色") } && appearanceControls.contains { $0.accessibilityLabel() == NL("界面文字") } && appearanceControls.contains { $0.title == NL("使用 Windows 紧凑间距") } && appearanceControls.contains { $0.title == NL("启用动画效果") }, "\(size) pt: Appearance settings group theme, font, density and animation controls")
      if size == 24, let bitmap = settings.bitmapImageRepForCachingDisplay(in: settings.bounds) { settings.cacheDisplay(in: settings.bounds, to: bitmap); try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("workflow-settings-24pt.png")) }
    }
    do {
      try check(ExplorerMotion.isEnabled(in: defaults) && ExplorerMotion.animationsEnabled && ExplorerMotion.allowsFade && ExplorerMotion.isEnabled == !ExplorerMotion.reduceMotion, "In-app animations default to enabled and track macOS Reduce Motion only for spatial motion")
      let motionHost = NSView(frame: NSRect(x: 0, y: 0, width: 850, height: 600))
      let motionSettings = EDSettingsBody(theme: "light", toolbar: [], shortcutRows: [], onTheme: { _ in }, onToolbar: nil, onShortcut: nil, shortcutDefaults: [:], folderDefaults: [:], onFolderDefaults: nil, onResetFolders: nil)
      motionSettings.browser = browser; motionSettings.openTab(EDSettingsBody.Tab.appearance.rawValue); motionSettings.frame = motionHost.bounds
      motionHost.addSubview(motionSettings)
      let motionWindow = NSWindow(contentRect: motionHost.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      motionWindow.isReleasedWhenClosed = false; motionWindow.contentView = motionHost
      defer { motionWindow.close(); ExplorerMotion.setEnabled(true, in: defaults) }
      motionSettings.layoutSubtreeIfNeeded()
      motionSettings.openTab(EDSettingsBody.Tab.system.rawValue); motionSettings.layoutSubtreeIfNeeded()
      let systemControls = descendants(motionSettings).compactMap { $0 as? NSButton }
      try check(systemControls.contains { $0.title == NL("启动时自动重连已连接过的 SMB 服务器") } && systemControls.contains { $0.title == NL("启用同服务器跨共享传输优化") } && systemControls.contains { $0.accessibilityLabel() == NL("终端应用") } && systemControls.contains { $0.title == NL("启用 Git / SVN 状态角标和右键菜单") }, "System & Network settings group SMB, terminal and version control controls")
      motionSettings.tabs[EDSettingsBody.Tab.system.rawValue].onNavigate?(124)
      try check(motionSettings.tabs[EDSettingsBody.Tab.about.rawValue].checked, "Right-arrow tab navigation wraps cleanly through all six settings tabs")
      motionSettings.tabs[EDSettingsBody.Tab.about.rawValue].onNavigate?(115)
      try check(motionSettings.tabs[EDSettingsBody.Tab.general.rawValue].checked, "Home key jumps to the first settings tab")
      motionSettings.tabs[EDSettingsBody.Tab.general.rawValue].onNavigate?(119)
      try check(motionSettings.tabs[EDSettingsBody.Tab.about.rawValue].checked, "End key jumps to the last settings tab")
      motionSettings.openTab(EDSettingsBody.Tab.appearance.rawValue); motionSettings.layoutSubtreeIfNeeded()
      guard let animationToggle = descendants(motionSettings).compactMap({ $0 as? EDButton }).first(where: { $0.title == NL("启用动画效果") }) else {
        throw NativeSmoke.Failure(description: "Missing animation toggle in Appearance settings")
      }
      try check(animationToggle.checked, "Appearance settings animation toggle starts checked")
      let probe = NSView(frame: NSRect(x: 10, y: 10, width: 120, height: 40))
      probe.wantsLayer = true
      motionHost.addSubview(probe)
      guard let probeLayer = probe.layer else { throw NativeSmoke.Failure(description: "Missing probe layer") }
      probeLayer.opacity = 0
      ExplorerMotion.animateEntrance(of: probe, key: "test.entrance")
      ExplorerMotion.animateOpacityReveal(of: probe, duration: 0.12, reducedDuration: 0.07, key: "test.reveal")
      ExplorerMotion.animateOpacity(probeLayer, to: 1, animated: true)
      try check(!(probeLayer.animationKeys() ?? []).isEmpty, "Enabled animations attach transition/fade animations")
      if ExplorerMotion.isEnabled {
        ExplorerMotion.animatePress(of: probe, pressed: true)
      }
      animationToggle.onPress?()
      try check(!animationToggle.checked && defaults.object(forKey: ExplorerMotion.preferenceKey) as? Bool == false && !ExplorerMotion.animationsEnabled && !ExplorerMotion.allowsFade && !ExplorerMotion.isEnabled, "Toggling off animations persists preference and disables spatial motion and fades immediately")
      probeLayer.removeAllAnimations()
      ExplorerMotion.animatePress(of: probe, pressed: false)
      try check(CATransform3DEqualToTransform(probeLayer.transform, CATransform3DIdentity) && (probeLayer.animationKeys() ?? []).isEmpty, "Disabling animations resets press transform cleanly without animation")
      probeLayer.opacity = 0
      ExplorerMotion.animateEntrance(of: probe, key: "test.entrance")
      ExplorerMotion.animateOpacityReveal(of: probe, duration: 0.12, reducedDuration: 0.07, key: "test.reveal")
      ExplorerMotion.animateFLIP(view: probe, dx: 24, dy: 12, key: "test.flip")
      ExplorerMotion.animateNudge(of: probe, dx: -3, dy: 0)
      ExplorerMotion.animateSpin(of: probe)
      ExplorerMotion.animateOpacity(probeLayer, to: 1, animated: true)
      let targetFrame = CGRect(x: 40, y: 30, width: 160, height: 48)
      ExplorerMotion.springLayerFrame(probeLayer, to: targetFrame, animated: true, stretchHeight: 6)
      let targetColor = NSColor.systemBlue.cgColor
      ExplorerMotion.animateBackgroundColor(probeLayer, to: targetColor, animated: true)
      try check(probeLayer.opacity == 1 && probeLayer.bounds.size == targetFrame.size && probeLayer.position == CGPoint(x: targetFrame.midX, y: targetFrame.midY) && probeLayer.backgroundColor == targetColor && (probeLayer.animationKeys() ?? []).isEmpty, "Disabled animations jump directly to final state with zero transition or fade animations")
      motionSettings.openTab(EDSettingsBody.Tab.toolbar.rawValue); motionSettings.layoutSubtreeIfNeeded()
      let settingsContentAnimations = descendants(motionSettings).compactMap { $0.layer?.animationKeys() }.flatMap { $0 }
      try check(!settingsContentAnimations.contains { $0.hasPrefix("explorer.settings.tab") }, "Switching settings tabs skips entrance and fade animations when disabled")
      let reopenedSettings = EDSettingsBody(theme: "light", toolbar: [], shortcutRows: [], onTheme: { _ in }, onToolbar: nil, onShortcut: nil, shortcutDefaults: [:], folderDefaults: [:], onFolderDefaults: nil, onResetFolders: nil)
      reopenedSettings.browser = browser; reopenedSettings.openTab(EDSettingsBody.Tab.appearance.rawValue); reopenedSettings.frame = motionHost.bounds; reopenedSettings.layoutSubtreeIfNeeded()
      let reopenedToggle = descendants(reopenedSettings).compactMap { $0 as? EDButton }.first { $0.title == NL("启用动画效果") }
      try check(reopenedToggle?.checked == false, "Reopened settings reflect persisted disabled animation preference")
      defaults.set(true, forKey: ExplorerMotion.preferenceKey)
      NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
      try await until { ExplorerMotion.animationsEnabled }
      try check(ExplorerMotion.animationsEnabled && ExplorerMotion.allowsFade, "UserDefaults change notification synchronizes animation preference")
    }
    // UNC address bar routing: skip local completion, reject malformed UNC, and navigate/remember normalized SMB share.
    try check(NativeAddressPath.prefix("\\\\192.168.1.10\\share/") == nil, "UNC addresses skip local folder autocomplete")
    let uncRoot = root.appendingPathComponent("UNCShare", isDirectory: true)
    let uncSub = uncRoot.appendingPathComponent("Reports", isDirectory: true)
    try fm.createDirectory(at: uncSub, withIntermediateDirectories: true)
    var mountedUNCInputs: [String] = []
    browser.addressBar.editBox.connectSMB = { input in
      let target = try NativeNetwork.parseSMBTarget(input)
      mountedUNCInputs.append(target.mountURL.absoluteString)
      let dest = try NativeNetwork.resolveSubpath(target.subpath, inside: uncRoot)
      return (target.mountURL, dest)
    }
    browser.errorClose.onPress?()
    browser.addressBar.editBox._HandleUserAction("\\\\\\192.168.1.10")
    try await until { browser.lastError != nil }
    try check(browser.lastError == NL("请输入有效的 SMB 服务器地址，例如 smb://server/share 或 \\\\192.168.1.10\\share。"), "Malformed triple-backslash UNC reports SMB address validation error")
    browser.errorClose.onPress?()
    browser.addressBar.editBox._HandleUserAction("\\\\192.168.1.10\\share\\Reports")
    try await until { browser.directory.path == uncSub.path && !browser.loading }
    try check(mountedUNCInputs == ["smb://192.168.1.10/share"] &&
              defaults.stringArray(forKey: "recentSMBServers")?.first == "smb://192.168.1.10/share", "Address bar UNC navigates into mounted subpath and remembers normalized SMB URL")

    var reconnectCancelled = false
    var reconnectStarted = false
    browser.reconnectServer = { _ in
      reconnectStarted = true
      do { try await Task.sleep(nanoseconds: 5_000_000_000) }
      catch { reconnectCancelled = Task.isCancelled }
      return nil
    }
    await Task.yield(); browser.reconnectSavedServers(); try await until { reconnectStarted }; browser.stopObserving()
    try await until { reconnectCancelled }
    try check(reconnectCancelled, "Closing the owner cancels pending reconnect")
    try check(!window.isVisible, "All workflow checks leave the desktop foreground unchanged")
    return checks
  }
}
