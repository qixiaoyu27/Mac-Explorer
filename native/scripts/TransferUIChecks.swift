import AppKit
import ExplorerCore
import ObjectiveC

@MainActor private final class TransferUIDrag: NSObject, NSDraggingInfo {
  let draggingDestinationWindow: NSWindow?
  let draggingPasteboard: NSPasteboard
  let draggingLocation: NSPoint
  var draggingSequenceNumber: Int { draggingPasteboard.changeCount }
  var draggingSourceOperationMask: NSDragOperation = .copy
  var draggingSource: Any? { nil }
  var draggedImageLocation: NSPoint { draggingLocation }
  nonisolated var draggedImage: NSImage? { nil }
  var draggingFormation: NSDraggingFormation = .none
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 0
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }
  init(view: NSView, board: NSPasteboard, point: NSPoint) { draggingDestinationWindow = view.window; draggingPasteboard = board; draggingLocation = view.convert(point, to: nil) }
  func slideDraggedImage(to screenPoint: NSPoint) {}
  nonisolated override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
  func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
  func resetSpringLoading() {}
}

/// The bytes don't exist until a coordinated reader requests them.
private final class RemoteFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
  let presentedItemURL: URL?
  let presentedItemOperationQueue = OperationQueue()
  let bytes: Data
  init(_ url: URL, _ bytes: Data) {
    self.presentedItemURL = url; self.bytes = bytes
    presentedItemOperationQueue.maxConcurrentOperationCount = 1
  }
  func relinquishPresentedItem(toReader reader: @escaping ((() -> Void)?) -> Void) {
    try? bytes.write(to: presentedItemURL!)
    reader(nil)
  }
}

private final class DelayedFileURL: NSObject, NSPasteboardItemDataProvider {
  let url: URL
  var requests = 0
  init(_ url: URL) { self.url = url }
  func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
    requests += 1
    item.setString(url.absoluteString, forType: type)
  }
}

@main enum TransferUIChecks {
  @MainActor static func main() async {
    do { try await run() }
    catch { fputs("TransferUIChecks FAILED: \(error)\n", stderr); exit(1) }
  }
  @MainActor static func run() async throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let suppress: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in }
    let replacement = imp_implementationWithBlock(suppress)
    let methods = [#selector(NSWindow.orderFront(_:)), #selector(NSWindow.makeKeyAndOrderFront(_:))].map { class_getInstanceMethod(NSWindow.self, $0)! }
    let originals = methods.map { method_setImplementation($0, replacement) }
    defer { for (method, original) in zip(methods, originals) { method_setImplementation(method, original) }; imp_removeBlock(replacement) }
    NativeLanguage.load(from: URL(fileURLWithPath: CommandLine.arguments[1])); NativeLanguage.mode = "zh-CN"
    let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("native-transfer-ui-" + UUID().uuidString)
    let source = root.appendingPathComponent("source"), target = root.appendingPathComponent("target"), empty = root.appendingPathComponent("empty")
    for directory in [source, target, empty, target.appendingPathComponent("folder")] { try fm.createDirectory(at: directory, withIntermediateDirectories: true) }
    let file = source.appendingPathComponent("item.txt"), existing = target.appendingPathComponent("item.txt")
    try Data("source".utf8).write(to: file); try Data("existing".utf8).write(to: existing)
    let suite = "native-transfer-ui." + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
    defaults.set(false, forKey: "versionControl"); defaults.set(false, forKey: "serverSideTransfer")
    let browser = BrowserController(initial: target, defaults: defaults); browser.home = root
    let board = NSPasteboard(name: .init(suite)); board.writeObjects([file as NSURL]); browser.filePasteboard = board
    let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1050, height: 700), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentViewController = browser
    defer { browser.stopObserving(); window.close(); board.releaseGlobally(); defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
    var checks: [String] = []
    func check(_ value: @autoclosure () throws -> Bool, _ text: String) throws { guard try value() else { throw NativeSmoke.Failure(description: text) }; checks.append(text) }
    try check(FileIconView().registeredDraggedTypes.isEmpty, "Read-only file icons leave incoming drops to the file pane")
    func until(line: Int = #line, _ predicate: () -> Bool) async throws {
      let deadline = Date().addingTimeInterval(8)
      while !predicate() { guard Date() < deadline else { throw NativeSmoke.Failure(description: "Transfer UI timed out at line \(line), after \(checks.count) checks") }; try await Task.sleep(nanoseconds: 20_000_000) }
    }
    browser.reload()
    try await until { !browser.loading && browser.entries.count == 2 }
    for directory in [target, empty] {
      browser.navigate(to: directory); try await until { !browser.loading && browser.directory.path == directory.path }
      for mode: ExplorerLayoutMode in [.icons, .list, .tiles, .content] {
        browser.mode = mode; browser.updateMode(persist: false); browser.view.layoutSubtreeIfNeeded()
        let collection = browser.collection, layout = collection.collectionViewLayout!
        layout.prepare()
        try check(!collection.isHiddenOrHasHiddenAncestor, "\(mode): loaded folders keep their drop receiver visible, including empty folders")
        if browser.entries.isEmpty {
          let center = NSPoint(x: browser.emptyIcon.frame.midX, y: browser.emptyIcon.frame.midY)
          let hit = browser.content.hitTest(browser.content.convert(center, to: browser.content.superview))
          try check(hit === collection || hit?.isDescendant(of: collection) == true, "\(mode): the empty-folder message passes hits through to the file view")
        }
        for point in [NSPoint(x: 5, y: 5), NSPoint(x: collection.visibleRect.maxX - 5, y: collection.visibleRect.maxY - 5)] {
          let attributes = layout.layoutAttributesForDropTarget(at: point)
          try check(attributes?.representedElementCategory == .interItemGap && attributes?.indexPath?.item == browser.entries.count, "\(mode): empty canvas and margins propose a background drop")
          let drag = TransferUIDrag(view: collection, board: board, point: point)
          try check(collection.draggingEntered(drag) == .copy, "\(mode): AppKit accepts an external file over the background")
          collection.draggingExited(drag)
        }
        for (row, entry) in browser.entries.enumerated() {
          let index = IndexPath(item: row, section: 0), frame = layout.layoutAttributesForItem(at: index)!.frame
          let point = NSPoint(x: frame.midX, y: frame.midY)
          try check(layout.layoutAttributesForDropTarget(at: point)?.indexPath == index, "\(mode): item centers retain their actual drop target")
          var proposed: NSIndexPath = index as NSIndexPath, operation: NSCollectionView.DropOperation = .on
          let drag = TransferUIDrag(view: collection, board: board, point: point)
          let accepted = browser.collectionView(collection, validateDrop: drag, proposedIndexPath: &proposed, dropOperation: &operation)
          try check(accepted == .copy && operation == (entry.isDirectory ? .on : .before), "\(mode): folders receive files and regular items target the current folder")
          if operation == .before { try check(layout.layoutAttributesForInterItemGap(before: proposed as IndexPath) != nil, "\(mode): proposed insertion targets have valid layout attributes") }
        }
      }
    }
    browser.navigate(to: target); try await until { !browser.loading && browser.entries.count == 2 }
    let folder = target.appendingPathComponent("folder"), payload = folder.appendingPathComponent("keep.txt")
    try Data("preserved".utf8).write(to: payload)
    for mode: ExplorerLayoutMode in [.details, .icons, .list, .tiles, .content] {
      browser.setView(mode, size: 64); browser.view.layoutSubtreeIfNeeded()
      let row = browser.entries.firstIndex { $0.url.path == folder.path }!
      let host: NSView = mode == .details ? browser.table : browser.collection
      let frame = mode == .details ? browser.table.rect(ofRow: row)
        : browser.collection.layoutAttributesForItem(at: IndexPath(item: row, section: 0))!.frame
      let drag = TransferUIDrag(view: host, board: board, point: NSPoint(x: frame.midX, y: frame.midY))
      for mask: NSDragOperation in [.move, .copy] {
        drag.draggingSourceOperationMask = mask
        board.clearContents(); board.writeObjects([folder as NSURL, existing as NSURL])
        let offered: NSDragOperation, accepted: Bool
        if mode == .details {
          offered = browser.tableView(browser.table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
          accepted = browser.tableView(browser.table, acceptDrop: drag, row: row, dropOperation: .on)
        } else {
          var proposed = IndexPath(item: row, section: 0) as NSIndexPath, operation = NSCollectionView.DropOperation.on
          offered = browser.collectionView(browser.collection, validateDrop: drag, proposedIndexPath: &proposed, dropOperation: &operation)
          accepted = browser.collectionView(browser.collection, acceptDrop: drag, indexPath: proposed as IndexPath, dropOperation: operation)
        }
        try check(offered.isEmpty && !accepted && !browser.busy && browser.lastError == nil, "\(mode): releasing a selection onto its own folder silently rejects \(mask == .move ? "move" : "copy")")
      }
      board.clearContents(); board.writeObjects([folder as NSURL, existing as NSURL])
      let viewport = browser.content.fileViewport
      let background = TransferUIDrag(view: browser.content, board: board, point: NSPoint(x: viewport.maxX - 5, y: viewport.maxY - 5))
      background.draggingSourceOperationMask = .move
      let backgroundAccepted = mode == .details
        ? browser.tableView(browser.table, acceptDrop: background, row: -1, dropOperation: .on)
        : browser.collectionView(browser.collection, acceptDrop: background, indexPath: IndexPath(item: browser.entries.count, section: 0), dropOperation: .before)
      try check(backgroundAccepted, "\(mode): background release still accepts a same-directory move")
      try await until { !browser.busy && !browser.loading }
      try check(browser.lastError == nil && (try Data(contentsOf: payload)) == Data("preserved".utf8) && (try Data(contentsOf: existing)) == Data("existing".utf8), "\(mode): same-directory release leaves files intact without a warning")
      let incoming = source.appendingPathComponent("incoming.txt"), moved = folder.appendingPathComponent("incoming.txt")
      try Data("incoming".utf8).write(to: incoming)
      board.clearContents(); board.writeObjects([incoming as NSURL])
      drag.draggingSourceOperationMask = .move
      let movedIntoFolder = mode == .details
        ? browser.tableView(browser.table, acceptDrop: drag, row: row, dropOperation: .on)
        : browser.collectionView(browser.collection, acceptDrop: drag, indexPath: IndexPath(item: row, section: 0), dropOperation: .on)
      try check(movedIntoFolder, "\(mode): dropping into a different folder still accepts a move")
      try await until { !browser.busy && !browser.loading }
      try check(browser.lastError == nil && !fm.fileExists(atPath: incoming.path) && (try Data(contentsOf: moved)) == Data("incoming".utf8), "\(mode): a valid folder drop moves the file intact")
      try fm.removeItem(at: moved)
    }
    board.clearContents(); board.writeObjects([target as NSURL])
    browser.togglePin(target)
    guard let sidebar = browser.sidebarDocument.subviews.compactMap({ $0 as? ExplorerSidebarRow }).first(where: { $0.placePath == target.path }) else {
      throw NativeSmoke.Failure(description: "Missing pinned transfer destination")
    }
    let centre = TransferUIDrag(view: sidebar, board: board, point: NSPoint(x: 45, y: 18))
    try check(sidebar.draggingEntered(centre).isEmpty && !sidebar.fileDropHovered, "Self-drop stays unhighlighted")
    board.clearContents(); board.writeObjects([file as NSURL])
    try check(!sidebar.draggingUpdated(centre).isEmpty && sidebar.fileDropHovered, "Sidebar highlights a valid file destination")
    sidebar.draggingExited(centre)
    try check(!sidebar.fileDropHovered, "Sidebar clears highlight on exit")
    board.clearContents(); board.writeObjects([target as NSURL])
    let tab = browser.tabsDocument.subviews.compactMap { $0 as? ExplorerTabView }.first!
    let tabDrag = TransferUIDrag(view: tab, board: board, point: .zero)
    try check(tab.draggingEntered(tabDrag).isEmpty && !tab.performDragOperation(tabDrag), "Folder tabs reject their own folder without starting a transfer")
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    let breadcrumb = descendants(browser.addressBar).compactMap { $0 as? ExplorerButton }.first { $0.title == target.lastPathComponent }!
    let breadcrumbDrag = TransferUIDrag(view: breadcrumb, board: board, point: .zero)
    try check(breadcrumb.draggingEntered(breadcrumbDrag).isEmpty && !breadcrumb.performDragOperation(breadcrumbDrag), "Address breadcrumbs reject their own folder without starting a transfer")
    board.clearContents(); board.writeObjects([existing as NSURL])
    let viewport = browser.content.fileViewport
    let copy = TransferUIDrag(view: browser.content, board: board, point: NSPoint(x: viewport.maxX - 5, y: viewport.maxY - 5))
    try check(browser.collectionView(browser.collection, acceptDrop: copy, indexPath: IndexPath(item: browser.entries.count, section: 0), dropOperation: .before), "Copying within the current folder is still accepted")
    try await until { !browser.busy && !browser.loading }
    let duplicate = browser.entries.first { $0.url != existing && !$0.isDirectory }
    try check(browser.lastError == nil && duplicate != nil && (try Data(contentsOf: duplicate!.url)) == Data("existing".utf8), "Same-directory copying creates a numbered duplicate")
    try fm.removeItem(at: duplicate!.url)
    board.clearContents(); board.writeObjects([file as NSURL])
    let trash = root.appendingPathComponent(".Trash")
    try fm.createDirectory(at: trash, withIntermediateDirectories: false)
    browser.testTrashDirectory = trash
    defaults.set(true, forKey: "skipTrashConfirmation")
    let discard = source.appendingPathComponent("discard.txt")
    try Data("recoverable".utf8).write(to: discard)
    board.clearContents(); board.writeObjects([discard as NSURL])
    guard let trashRow = browser.sidebarDocument.subviews.compactMap({ $0 as? ExplorerSidebarRow }).first(where: { $0.accessibilityLabel() == NL("回收站") }) else {
      throw NativeSmoke.Failure(description: "Missing sidebar recycle bin")
    }
    let dragBoard = NSPasteboard(name: .init(suite + ".drag"))
    defer { dragBoard.releaseGlobally() }
    dragBoard.writeObjects([discard as NSURL])
    board.clearContents(); board.writeObjects([file as NSURL])
    let externalVersion = board.changeCount
    let trashDrag = TransferUIDrag(view: trashRow, board: dragBoard, point: NSPoint(x: 45, y: 18))
    try check(trashRow.draggingEntered(trashDrag).isEmpty && !trashRow.fileDropHovered, "Recycle bin rejects copy-only drags")
    trashDrag.draggingSourceOperationMask = .move
    try check(trashRow.draggingUpdated(trashDrag) == .move && trashRow.fileDropHovered, "Recycle bin highlights movable files")
    try check(trashRow.performDragOperation(trashDrag) && !trashRow.fileDropHovered, "Recycle bin accepts the drop and clears highlighting")
    let recycled = trash.appendingPathComponent(discard.lastPathComponent)
    try await until { !browser.busy && !browser.loading && fm.fileExists(atPath: recycled.path) }
    try check(board.changeCount == externalVersion, "Trashing a different file preserves external clipboard data")
    try check(!fm.fileExists(atPath: discard.path) && fm.fileExists(atPath: file.path), "Drop recycles only the dragged file")
    browser.undoFiles()
    try await until { !browser.busy && !browser.loading && fm.fileExists(atPath: discard.path) }
    try check(try Data(contentsOf: discard) == Data("recoverable".utf8) && !fm.fileExists(atPath: recycled.path), "Undo restores the dragged file intact")

    let alias = source.appendingPathComponent("trash-alias"), prior = trash.appendingPathComponent("prior.txt")
    try fm.createSymbolicLink(at: alias, withDestinationURL: trash)
    try Data("prior".utf8).write(to: prior)
    board.clearContents(); board.writeObjects([discard as NSURL, alias.appendingPathComponent("prior.txt") as NSURL])
    guard let currentTrash = browser.sidebarDocument.subviews.compactMap({ $0 as? ExplorerSidebarRow }).first(where: { $0.accessibilityLabel() == NL("回收站") }) else {
      throw NativeSmoke.Failure(description: "Missing sidebar recycle bin after undo")
    }
    let mixed = TransferUIDrag(view: currentTrash, board: board, point: NSPoint(x: 45, y: 18))
    mixed.draggingSourceOperationMask = .move
    _ = currentTrash.performDragOperation(mixed)
    try await until { !browser.busy && !browser.loading }
    try check(fm.fileExists(atPath: discard.path) && fm.fileExists(atPath: prior.path) &&
              (try Data(contentsOf: discard)) == Data("recoverable".utf8) && (try Data(contentsOf: prior)) == Data("prior".utf8) &&
              !fm.fileExists(atPath: recycled.path), "Reject the whole drop when a parent symlink leads into Trash")
    try fm.removeItem(at: alias); try fm.removeItem(at: prior)

    for action in ["skip", "sheet-cancel", "escape", "cancel", "close", "keep-both", "retry", "replace"] {
      fputs("Collision fixture: \(action)\n", stderr)
      if action == "replace" { try Data("replace-original".utf8).write(to: existing) }
      let panel = NativeTransferPanel(parent: window, showsWindows: false)
      var result: FileActionResult?
      let store = browser.trashStore
      browser.runTransferOperation(panel: panel, completion: { result = $0 }) { control in
        FileActions.transfer([file], to: target, move: false, control: control, testTrash: trash, trashStore: store)
      }
      try await until { panel.pendingAlert != nil }
      let alert = panel.pendingAlert!.0
      if action == "close" { panel.window.performClose(nil) }
      else if action == "cancel" { panel.cancel.performClick(nil) }
      else {
        if action == "retry" { try fm.moveItem(at: existing, to: target.appendingPathComponent("previous.txt")) }
        let titles = ["retry": "重试", "keep-both": "保留两者", "skip": "跳过", "sheet-cancel": "取消", "replace": "替换"]
        let offset = alert.buttons.firstIndex { $0.title == NL(titles[action] ?? "取消") } ?? -1
        panel.resolve(alert, response: action == "escape" ? .cancel : .init(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + offset))
      }
      try await until { !browser.busy && result != nil }
      try check(panel.pendingAlert == nil && panel.control == nil && !panel.window.isVisible, "\(action): collision resolves the worker and closes its transfer panel")
      try check(try Data(contentsOf: file) == Data("source".utf8), "\(action): resolving a copy collision preserves the source")
      let old = action == "replace" ? trash.appendingPathComponent("item.txt")
        : action == "retry" ? target.appendingPathComponent("previous.txt") : existing
      let priorContents = action == "replace" ? "replace-original" : "existing"
      try check(try Data(contentsOf: old) == Data(priorContents.utf8), "\(action): the previous destination remains recoverable")
      if action == "replace" {
        try check(result!.errors.isEmpty && result!.succeeded == [existing] && (try Data(contentsOf: existing)) == Data("source".utf8), "Replace publishes the copied file at the requested name")
        try check(store.original(old)?.resolvingSymlinksInPath().path == existing.resolvingSymlinksInPath().path, "Replace records the recycled file's original location")
      }
      if action == "keep-both" || action == "retry" { try check(result!.succeeded.count == 1, "\(action): selected collision decision finishes the copy") }
      panel.resolve(alert, response: .alertFirstButtonReturn)
      if action == "keep-both" { try fm.removeItem(at: result!.succeeded[0]) }
    }
    let next = NativeTransferPanel(parent: window, showsWindows: false)
    browser.runTransferOperation(panel: next) { control in FileActions.transfer([file], to: empty, move: false, control: control) }
    try await until { !browser.busy && fm.fileExists(atPath: empty.appendingPathComponent("item.txt").path) }
    try check(try Data(contentsOf: empty.appendingPathComponent("item.txt")) == Data("source".utf8), "A new transfer succeeds in the same browser after collision cancellation")
    do {
      let panel = NativeTransferPanel(parent: nil, showsWindows: false)
      let name = "com.apple.provenance"
      func refusal(_ attribute: String, moving: Bool = false) -> FileTransferProblem {
        FileTransferProblem(source: file, destination: existing, message: attribute, propertyLoss: true, moving: moving, smbCopyAttribute: attribute)
      }
      var replies = [FileTransferDecision]()
      for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
        panel.problem(refusal(name)) { replies.append($0) }
        guard let alert = panel.pendingAlert?.0 else { throw NativeSmoke.Failure(description: "Missing SMB attribute consent sheet") }
        try check(alert.suppressionButton?.state == .off, "Remembering an SMB attribute refusal requires explicit opt-in")
        alert.suppressionButton?.state = .on
        panel.resolve(alert, response: response)
      }
      panel.problem(refusal(name)) { replies.append($0) }
      try check(replies == [.retry, .continueWithoutProperties, .continueWithoutProperties] && panel.pendingAlert == nil, "Only Copy anyway remembers the refused attribute for this transfer")
      panel.problem(refusal("com.apple.FinderInfo")) { replies.append($0) }
      try check(panel.pendingAlert != nil, "A different attribute still asks for consent")
      if let alert = panel.pendingAlert?.0 { panel.resolve(alert, response: .alertThirdButtonReturn) }
      panel.problem(refusal(name, moving: true)) { replies.append($0) }
      try check(panel.pendingAlert?.0.showsSuppressionButton == false, "A move never reuses the copy exception")
      panel.close()
      let fresh = NativeTransferPanel(parent: nil, showsWindows: false)
      fresh.problem(refusal(name)) { replies.append($0) }
      try check(fresh.pendingAlert != nil, "SMB attribute consent never carries over to another transfer")
      fresh.close()
    }
    for login in [false, true] {
      let panel = NativeTransferPanel(parent: nil, showsWindows: false); panel.control = FileTransferControl()
      var replies = 0
      if login { panel.login(server: "fixture.invalid", account: "fixture", previous: nil, error: nil) { _ in replies += 1 } }
      else { panel.present(NSAlert()) { _ in replies += 1 } }
      let alert = panel.pendingAlert!.0
      panel.cancel.performClick(nil); panel.resolve(alert, response: .alertFirstButtonReturn); panel.close()
      try check(replies == 1 && panel.pendingAlert == nil, "Cancelling \(login ? "login" : "keychain warning") releases exactly one reply, including late sheet callbacks")
    }
    let panel = NativeTransferPanel(parent: nil, showsWindows: false); panel.control = FileTransferControl()
    var answers: [String] = []
    let first = NSAlert(), second = NSAlert()
    panel.present(first) { _ in answers.append("first") }; panel.resolve(first, response: .alertFirstButtonReturn)
    panel.present(second) { _ in answers.append("second") }; panel.resolve(first, response: .abort)
    try check(answers == ["first"] && panel.pendingAlert?.0 === second, "A late callback cannot resolve the next sheet")
    panel.close(); try check(answers == ["first", "second"], "Closing the panel releases any final pending reply")
    // A private board simulates Windows App's delayed file URL. Do not touch
    // the user's clipboard, TCC settings, or real Remote Desktop container.
    let container = root.resolvingSymlinksInPath().appendingPathComponent("Data/tmp", isDirectory: true)
    let batch = container.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let pasteTarget = root.appendingPathComponent("paste", isDirectory: true)
    for directory in [batch, pasteTarget] { try fm.createDirectory(at: directory, withIntermediateDirectories: true) }
    let remote = batch.appendingPathComponent("远程 file #1.zip")
    let copied = pasteTarget.appendingPathComponent(remote.lastPathComponent)
    let remoteBytes = Data((0..<4097).map { UInt8(truncatingIfNeeded: $0) })
    func placeholder(_ file: URL) throws {
      try Data().write(to: file)
      let handle = try FileHandle(forWritingTo: file)
      defer { try? handle.close() }
      try handle.truncate(atOffset: UInt64(remoteBytes.count))
    }
    try placeholder(remote)
    let presenter = RemoteFilePresenter(remote, remoteBytes)
    NSFileCoordinator.addFilePresenter(presenter)
    defer { NSFileCoordinator.removeFilePresenter(presenter) }
    var paste = WindowsAppPaste(root: container)
    try check(paste.matches(remote) && !paste.matches(file) &&
      !paste.matches(container.appendingPathComponent("not-a-batch/name.zip")) &&
      !paste.matches(batch.appendingPathComponent("sub/path.zip")) &&
      !paste.matches(URL(string: "file://remote.invalid" + remote.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!)!),
      "Remote authorization is restricted to local Windows App batch URLs")
    let link = batch.appendingPathComponent("linked")
    try fm.createSymbolicLink(at: link, withDestinationURL: file)
    do { _ = try paste.requiresPermission([link]); throw NativeSmoke.Failure(description: "Accepted a linked RDP source") }
    catch WindowsAppPaste.Failure.changed { checks.append("Remote source links are rejected before authorization") }
    browser.navigate(to: pasteTarget)
    try await until { !browser.loading && browser.directory.path == pasteTarget.path }
    let provider = DelayedFileURL(remote)
    let item = NSPasteboardItem()
    item.setDataProvider(provider, forTypes: [.fileURL])
    board.clearContents(); board.writeObjects([item])
    let before = board.changeCount
    paste.requestFolder = { _, _ in preconditionFailure("Readable clipboard sources need no grant") }
    browser.windowsAppPaste = paste
    browser.reload(); try await until { !browser.loading }
    try check(provider.requests == 0, "Reload does not materialize a promised file URL")
    browser.executeAction("paste"); try await until { !browser.busy && !browser.loading }
    try check(provider.requests > 0 && board.changeCount == before, "Explicit paste requests the file URL and leaves the clipboard intact")
    try check(try Data(contentsOf: copied) == remoteBytes && Data(contentsOf: remote) == remoteBytes, "Remote copy preserves both source and destination bytes")
    browser.executeAction("undo"); try await until { !browser.busy && !browser.loading }
    try check(!fm.fileExists(atPath: copied.path) && fm.fileExists(atPath: remote.path), "Undo removes only the pasted copy into fixture Trash")
    let marker = root.appendingPathComponent("access-granted")
    paste.requiresPermission = { _ in !FileManager.default.fileExists(atPath: marker.path) }
    paste.requestFolder = { _, _ in nil }
    browser.windowsAppPaste = paste
    browser.executeAction("paste"); try await until { !browser.busy }
    try check(!fm.fileExists(atPath: copied.path) && board.changeCount == before, "Cancelling folder access preserves the board and target")
    paste.requestFolder = { _, _ in container.deletingLastPathComponent() }
    browser.windowsAppPaste = paste
    browser.executeAction("paste"); try await until { !browser.busy }
    try check(!fm.fileExists(atPath: copied.path) && defaults.data(forKey: WindowsAppPaste.bookmarkKey) == nil, "A broader folder is never accepted or saved")
    paste.requestFolder = { _, requested in requested }
    browser.windowsAppPaste = paste
    browser.executeAction("paste"); try await until { !browser.busy }
    try check(!fm.fileExists(atPath: copied.path) && defaults.data(forKey: WindowsAppPaste.bookmarkKey) == nil, "Still-denied access cannot start a transfer")
    paste.requestFolder = { _, requested in
      try? Data().write(to: marker)
      board.clearContents(); board.writeObjects([file as NSURL])
      return requested
    }
    browser.windowsAppPaste = paste
    browser.executeAction("paste"); try await until { !browser.busy }
    try check(!fm.fileExists(atPath: copied.path) && !fm.fileExists(atPath: pasteTarget.appendingPathComponent(file.lastPathComponent).path), "A changed clipboard invalidates pending paste")
    try fm.removeItem(at: marker)
    defaults.removeObject(forKey: WindowsAppPaste.bookmarkKey)
    let another = batch.appendingPathComponent("empty.txt")
    try Data().write(to: another)
    board.clearContents(); board.writeObjects([remote as NSURL, another as NSURL])
    paste.requestFolder = { _, requested in try? Data().write(to: marker); return requested }
    browser.windowsAppPaste = paste
    browser.executeAction("move-here"); try await until { !browser.busy && !browser.loading }
    try check(try Data(contentsOf: copied) == remoteBytes && Data(contentsOf: remote) == remoteBytes &&
      Data(contentsOf: pasteTarget.appendingPathComponent(another.lastPathComponent)).isEmpty && fm.fileExists(atPath: another.path),
      "Authorization resumes a multi-file paste as copy even for Move Items Here")
    let tree = batch.appendingPathComponent("tree", isDirectory: true)
    let nested = tree.appendingPathComponent("nested/item")
    try fm.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
    try placeholder(nested)
    let rejected = WindowsAppClipboard.copy([tree], remote: [tree], to: pasteTarget, control: FileTransferControl())
    try check(rejected.errors.count == 1 && !fm.fileExists(atPath: pasteTarget.appendingPathComponent("tree").path),
      "A nested expired promise prevents publishing the folder")
    try remoteBytes.write(to: nested)
    let delivered = WindowsAppClipboard.copy([tree], remote: [tree], to: pasteTarget, control: FileTransferControl())
    try check(try delivered.errors.isEmpty && Data(contentsOf: pasteTarget.appendingPathComponent("tree/nested/item")) == remoteBytes,
      "Delivered remote folders preserve nested content")
    let expired = batch.appendingPathComponent("expired.zip")
    try placeholder(expired)
    let partial = WindowsAppClipboard.copy([expired, file], remote: [expired], to: pasteTarget, control: FileTransferControl())
    try check(partial.errors.count == 1 && !fm.fileExists(atPath: pasteTarget.appendingPathComponent(expired.lastPathComponent).path) &&
      partial.succeeded.count == 1 && partial.changes.count == 1, "Expired sparse promises fail without publishing zeros or suppressing a valid item")
    let cancelled = FileTransferControl()
    cancelled.cancel()
    let aborted = WindowsAppClipboard.copy([remote], remote: [remote], to: pasteTarget, control: cancelled)
    try check(aborted.succeeded.isEmpty && aborted.changes.isEmpty && !aborted.errors.isEmpty, "Cancelled remote paste never publishes an item")
    try Data("keep".utf8).write(to: copied)
    let collision = WindowsAppClipboard.copy([remote], remote: [remote], to: pasteTarget, control: FileTransferControl())
    try check(try collision.succeeded.isEmpty && Data(contentsOf: copied) == Data("keep".utf8) &&
      Data(contentsOf: remote) == remoteBytes, "Remote copy uses the normal no-overwrite collision policy")
    try await Task.sleep(nanoseconds: 350_000_000)
    try check(!NSApp.windows.contains { $0.isVisible }, "Transfer checks never display or focus a window, including delayed progress panels")
    try JSONSerialization.data(withJSONObject: ["passed": true, "checks": checks], options: [.prettyPrinted]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("report.json"))
  }
}
