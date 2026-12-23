import AppKit
import Darwin
import ExplorerCore
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

final class NativeIconService {
  private var process: Process?
  private var input: FileHandle?
  private var output: FileHandle?
  private var buffer = Data()
  private var requests: [Int: (NSImage?) -> Void] = [:]
  private var nextID = 0

  func request(path: String, pixels: Int, completion: @escaping (NSImage?) -> Void) {
    var requestID: Int?
    do {
      if process == nil { try start() }
      nextID += 1; let id = nextID; requestID = id; requests[id] = completion
      var data = try JSONSerialization.data(withJSONObject: ["id": id, "path": path, "pixels": pixels]); data.append(10)
      try input?.write(contentsOf: data)
      DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.requests.removeValue(forKey: id)?(nil) }
    } catch {
      if let requestID { requests.removeValue(forKey: requestID) }
      completion(nil)
    }
  }
  private func start() throws {
    guard let executable = Bundle.main.url(forResource: "file-icon", withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
    let worker = Process(), stdin = Pipe(), stdout = Pipe()
    worker.executableURL = executable; worker.standardInput = stdin; worker.standardOutput = stdout; worker.standardError = FileHandle.nullDevice
    input = stdin.fileHandleForWriting; output = stdout.fileHandleForReading
    stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      DispatchQueue.main.async { [weak self] in self?.receive(data) }
    }
    worker.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.stop() } }
    try worker.run(); process = worker
  }
  private func receive(_ data: Data) {
    guard !data.isEmpty else { return }; buffer.append(data)
    while let end = buffer.firstIndex(of: 10) {
      let line = buffer[..<end]; buffer.removeSubrange(...end)
      guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let id = object["id"] as? Int else { continue }
      var image: NSImage?
      if let text = object["data"] as? String, let comma = text.firstIndex(of: ","), let png = Data(base64Encoded: String(text[text.index(after: comma)...])) { image = NSImage(data: png) }
      requests.removeValue(forKey: id)?(image)
    }
  }
  private func stop() {
    output?.readabilityHandler = nil; output = nil; input = nil; process = nil; buffer.removeAll()
    let callbacks = requests.values; requests.removeAll(); callbacks.forEach { $0(nil) }
  }
  deinit { output?.readabilityHandler = nil; try? input?.close(); process?.terminate() }
}

/// O4: Native in-process icon & thumbnail renderer eliminating external subprocess IPC,
/// PNG compression, Base64 encoding, and main-thread JSON/PNG decoding.
enum NativeInProcessIconRenderer {
  private static let renderQueue = DispatchQueue(
    label: "local.macexplorer.native-icon-render",
    qos: .userInitiated,
    attributes: .concurrent
  )
  private static let officeExtensions: Set<String> = ["doc", "docx", "xls", "xlsx", "ppt", "pptx"]
  private static let imageExtensions: Set<String> = [
    "png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "ico", "icns",
    "avif", "jxl", "jp2", "psd", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2",
  ]
  private static let bindingLock = NSLock()
  private static var defaultAppByExt: [String: String] = [:]

  static func invalidateExtensionBindings() {
    bindingLock.lock()
    defaultAppByExt.removeAll(keepingCapacity: true)
    bindingLock.unlock()
  }

  /// Fast per-file default-application signature without LaunchServices XPC on normal files.
  /// Uses a single kernel VFS getxattr check for per-file OpenWith overrides; regular files
  /// share a cached extension-level binding refreshed on window focus return.
  static func bindingSignature(for path: String, extLower: String) -> String {
    let override = path.withCString { path -> String? in
      let key = "com.apple.LaunchServices.OpenWith"
      func signature(_ bytes: UnsafeRawBufferPointer, count: Int) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in bytes.prefix(count) {
          hash ^= UInt64(byte)
          hash &*= 1099511628211
        }
        return "x:\(String(hash, radix: 16))"
      }

      // Darwin returns -1/ERANGE for a short buffer. Only large bindings
      // need a separate size query and allocation.
      return withUnsafeTemporaryAllocation(byteCount: 256, alignment: 1) { buffer in
        let length = getxattr(path, key, buffer.baseAddress, buffer.count, 0, XATTR_NOFOLLOW)
        if length > 0 { return signature(UnsafeRawBufferPointer(buffer), count: length) }
        guard length < 0, errno == ERANGE else { return nil }
        for _ in 0..<2 {
          let size = getxattr(path, key, nil, 0, 0, XATTR_NOFOLLOW)
          guard size > 0, size <= 1_048_576 else { break }
          var bytes = [UInt8](repeating: 0, count: size)
          let count = bytes.withUnsafeMutableBytes { getxattr(path, key, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
          if count > 0 { return bytes.withUnsafeBytes { signature($0, count: count) } }
          if errno != ERANGE { break }
        }
        // A racing or oversized attribute must not poison the extension cache.
        let url = URL(fileURLWithPath: String(cString: path))
        return "file:" + (NSWorkspace.shared.urlForApplication(toOpen: url)?.path ?? url.path)
      }
    }
    if let override { return override }
    if extLower.isEmpty {
      var info = stat()
      return lstat(path, &info) == 0 ? "mode:\(info.st_mode & 0o111)" : "d:"
    }
    bindingLock.lock()
    if let cached = defaultAppByExt[extLower] {
      bindingLock.unlock()
      return cached
    }
    bindingLock.unlock()

    let appPath: String
    if let uti = UTType(filenameExtension: extLower),
       let appURL = NSWorkspace.shared.urlForApplication(toOpen: uti) {
      appPath = appURL.path
    } else {
      appPath = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: path))?.path ?? ""
    }
    let sig = "d:\(appPath)"
    bindingLock.lock()
    defaultAppByExt[extLower] = sig
    bindingLock.unlock()
    return sig
  }

  /// Whether this file has per-file visual content (photo, PDF, Office doc, app bundle, symlink)
  /// rather than a shared file-type icon.
  static func needsPerFileRender(extLower: String, isPackage: Bool, isSymbolicLink: Bool) -> Bool {
    if extLower.isEmpty || isPackage || isSymbolicLink { return true }
    if extLower == "pdf" || officeExtensions.contains(extLower) || imageExtensions.contains(extLower) {
      return true
    }
    return false
  }

  static func renderAsync(path: String, extLower: String, pixels: Int, completion: @escaping (NSImage) -> Void) {
    let clamped = min(512, max(32, pixels))
    if officeExtensions.contains(extLower) {
      let url = URL(fileURLWithPath: path)
      let request = QLThumbnailGenerator.Request(
        fileAt: url,
        size: CGSize(width: clamped, height: clamped),
        scale: 1,
        representationTypes: .thumbnail
      )
      let lock = NSLock()
      var finished = false
      QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        lock.unlock()
        let thumb = representation?.type == .thumbnail ? representation?.nsImage : nil
        renderQueue.async {
          let image = renderSync(path: path, extLower: extLower, pixels: clamped, officeThumbnail: thumb)
          DispatchQueue.main.async { completion(image) }
        }
      }
      renderQueue.asyncAfter(deadline: .now() + 8) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        lock.unlock()
        QLThumbnailGenerator.shared.cancel(request)
        let image = renderSync(path: path, extLower: extLower, pixels: clamped, officeThumbnail: nil)
        DispatchQueue.main.async { completion(image) }
      }
      return
    }

    renderQueue.async {
      let image = renderSync(path: path, extLower: extLower, pixels: clamped, officeThumbnail: nil)
      DispatchQueue.main.async { completion(image) }
    }
  }

  private static func imageThumbnail(path: String, extLower: String, pixels: Int) -> CGImage? {
    guard imageExtensions.contains(extLower) else { return nil }
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
      return nil
    }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: pixels,
    ] as CFDictionary)
  }

  private static func renderSync(path: String, extLower: String, pixels: Int, officeThumbnail: NSImage?) -> NSImage {
    autoreleasepool {
      let url = URL(fileURLWithPath: path)
      let isPDF = extLower == "pdf"
      var thumbnailImage: NSImage? = officeThumbnail
      var thumbnailCG: CGImage? = nil

      if thumbnailImage == nil {
        if isPDF {
          if let document = PDFDocument(url: url), !document.isLocked, let page = document.page(at: 0) {
            thumbnailImage = page.thumbnail(of: NSSize(width: pixels, height: pixels), for: .cropBox)
          }
        } else if let cg = imageThumbnail(path: path, extLower: extLower, pixels: pixels) {
          thumbnailCG = cg
        }
      }

      let hasThumb = thumbnailCG != nil || thumbnailImage != nil
      guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
              data: nil,
              width: pixels,
              height: pixels,
              bitsPerComponent: 8,
              bytesPerRow: pixels * 4,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
        return NSWorkspace.shared.icon(forFile: path)
      }

      ctx.interpolationQuality = .high
      let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
      ctx.clear(bounds)

      if let cg = thumbnailCG {
        let scale = min(bounds.width / CGFloat(cg.width), bounds.height / CGFloat(cg.height))
        let w = CGFloat(cg.width) * scale
        let h = CGFloat(cg.height) * scale
        let rect = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
        ctx.draw(cg, in: rect)
      } else {
        let icon = thumbnailImage ?? NSWorkspace.shared.icon(forFile: path)
        var imageBounds = bounds
        if thumbnailImage != nil && icon.size.width > 0 && icon.size.height > 0 {
          let scale = min(bounds.width / icon.size.width, bounds.height / icon.size.height)
          let w = icon.size.width * scale
          let h = icon.size.height * scale
          imageBounds = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
        }
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        nsCtx.imageInterpolation = .high
        if officeThumbnail != nil {
          NSColor.white.setFill()
          imageBounds.fill()
          NSColor(white: 0.72, alpha: 1).setStroke()
          let outline = NSBezierPath(rect: imageBounds.insetBy(dx: 0.5, dy: 0.5))
          outline.lineWidth = 1
          outline.stroke()
        }
        icon.draw(in: imageBounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
      }

      if hasThumb, let appURL = NSWorkspace.shared.urlForApplication(toOpen: url) {
        let badgeSize = CGFloat(pixels) * 0.34
        let badgeRect = CGRect(x: CGFloat(pixels) - badgeSize, y: 0, width: badgeSize, height: badgeSize)
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        NSWorkspace.shared.icon(forFile: appURL.path).draw(
          in: badgeRect, from: .zero, operation: .sourceOver, fraction: 1,
          respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high]
        )
        NSGraphicsContext.restoreGraphicsState()
      }

      if !hasThumb, let dataPtr = ctx.data {
        stripShadowInPlace(data: dataPtr.assumingMemoryBound(to: UInt8.self), pixels: pixels, bytesPerRow: ctx.bytesPerRow)
      }

      guard let outCG = ctx.makeImage() else {
        return NSWorkspace.shared.icon(forFile: path)
      }
      return NSImage(cgImage: outCG, size: NSSize(width: pixels, height: pixels))
    }
  }

  /// Fast single-allocation shadow attenuation matching legacy file-icon visual style.
  private static func stripShadowInPlace(data: UnsafeMutablePointer<UInt8>, pixels: Int, bytesPerRow: Int) {
    let total = pixels * pixels
    var minX = pixels, minY = pixels, maxX = -1, maxY = -1
    let p32 = UnsafeRawPointer(data).assumingMemoryBound(to: UInt32.self)
    for y in 0..<pixels {
      let rowBase = y * pixels
      for x in 0..<pixels {
        let px = p32[rowBase &+ x]
        let a = px >> 24
        if a > 127 {
          if x < minX { minX = x }
          if x > maxX { maxX = x }
          if y < minY { minY = y }
          if y > maxY { maxY = y }
        }
      }
    }
    if maxX < 0 { return }
    var shadowPixels = 0
    let threshold = max(12, total / 300)
    outer: for y in 0..<pixels {
      let rowBase = y * pixels
      let inY = y >= minY && y <= maxY
      for x in 0..<pixels {
        if inY && x >= minX && x <= maxX { continue }
        let px = p32[rowBase &+ x]
        let a = Int(px >> 24)
        if a <= 12 || a > 127 { continue }
        let r = Int(px & 0xFF)
        let g = Int((px >> 8) & 0xFF)
        let b = Int((px >> 16) & 0xFF)
        let hi = max(r, max(g, b))
        let lo = min(r, min(g, b))
        if hi &- lo <= 18 {
          shadowPixels &+= 1
          if shadowPixels >= threshold { break outer }
        }
      }
    }
    if shadowPixels < threshold { return }

    let w = maxX - minX + 1
    let h = maxY - minY + 1
    let dx = (pixels - w) / 2 - minX
    let dy = (pixels - h) / 2 - minY
    var copy = [UInt8](repeating: 0, count: pixels * bytesPerRow)
    copy.withUnsafeMutableBytes { dstBuf in
      let dst = dstBuf.baseAddress!.assumingMemoryBound(to: UInt8.self)
      for y in 0..<pixels {
        let ny = y + dy
        if ny < 0 || ny >= pixels { continue }
        let srow = data + y * bytesPerRow
        let drow = dst + ny * bytesPerRow
        for x in 0..<pixels {
          let nx = x + dx
          if nx < 0 || nx >= pixels { continue }
          let s = srow + x * 4
          let d = drow + nx * 4
          let alpha = Int(s[3])
          let maxc = max(Int(s[0]), max(Int(s[1]), Int(s[2])))
          if alpha < 100 && maxc * 3 <= alpha * 2 {
            d[0] = s[0] >> 2; d[1] = s[1] >> 2; d[2] = s[2] >> 2; d[3] = s[3] >> 2
          } else {
            d[0] = s[0]; d[1] = s[1]; d[2] = s[2]; d[3] = s[3]
          }
        }
      }
      memcpy(data, dst, pixels * bytesPerRow)
    }
  }
}
