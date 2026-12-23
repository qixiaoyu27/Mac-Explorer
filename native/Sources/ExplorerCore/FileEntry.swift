import Foundation

public struct FileEntry: Identifiable, Hashable, Sendable {
  public let url: URL
  public let name: String
  public let isDirectory: Bool
  public let isSymbolicLink: Bool
  public let isPackage: Bool
  public let size: Int64
  public let modified: Date?
  public let created: Date?
  public let resourceIdentifier: Data?
  public let added: Date?
  public var vcsMark: String? = nil
  public let isHidden: Bool

  public var id: String { url.path }

  private struct KindTable {
    let generation: UInt64
    let locale: String
    let folderLink: String
    let symlink: String
    let application: String
    let folder: String
    let genericFile: String
    let known: [String: String]
  }

  private static let kindLock = NSLock()
  private static var cachedKindTable: KindTable?

  public static func invalidateKindCache() {
    kindLock.lock()
    cachedKindTable = nil
    kindLock.unlock()
  }

  private static func currentKindTable() -> KindTable {
    let gen = NativeLanguage.generation
    let loc = NativeLanguage.locale
    kindLock.lock()
    if let table = cachedKindTable, table.generation == gen, table.locale == loc {
      kindLock.unlock()
      return table
    }
    kindLock.unlock()
    let table = KindTable(
      generation: gen,
      locale: loc,
      folderLink: NL("文件夹链接"),
      symlink: NL("符号链接"),
      application: NL("应用程序"),
      folder: NL("文件夹"),
      genericFile: NL("文件"),
      known: [
        "pdf": NL("PDF 文档"),
        "txt": NL("文本文档"),
        "md": NL("Markdown 文档"),
        "png": NL("PNG 图像"),
        "jpg": NL("JPEG 图像"),
        "jpeg": NL("JPEG 图像"),
        "heic": NL("HEIC 图像"),
        "zip": NL("ZIP 压缩文件"),
        "dmg": NL("磁盘映像"),
        "mp4": NL("MP4 视频"),
        "mov": NL("QuickTime 视频"),
        "mp3": NL("MP3 音频"),
        "docx": NL("Word 文档"),
        "xlsx": NL("Excel 工作簿"),
        "pptx": NL("PowerPoint 演示文稿"),
      ]
    )
    kindLock.lock()
    cachedKindTable = table
    kindLock.unlock()
    return table
  }

  /// Fast path-extension extraction matching URL.pathExtension semantics without CFURL bridging.
  @inline(__always)
  static func fastExtension(of name: String) -> Substring {
    // Strip trailing slashes if any
    var end = name.endIndex
    while end > name.startIndex, name[name.index(before: end)] == "/" {
      end = name.index(before: end)
    }
    guard end > name.startIndex else { return "" }
    // Find last dot after startIndex
    var idx = end
    while idx > name.startIndex {
      idx = name.index(before: idx)
      let ch = name[idx]
      if ch == "." {
        // Leading dot (e.g. ".hidden" or "/dir/.hidden") is not an extension
        if idx == name.startIndex || name[name.index(before: idx)] == "/" { return "" }
        let afterDot = name.index(after: idx)
        if afterDot == end { return "" }
        return name[afterDot..<end]
      }
      if ch == "/" { return "" }
    }
    return ""
  }

  public var kind: String {
    if !PerfConfig.o1LocalizationAndKind {
      if isSymbolicLink {
        return isDirectory ? NL("文件夹链接") : NL("符号链接")
      }
      if isDirectory { return isPackage ? NL("应用程序") : NL("文件夹") }
      let fileExtension = url.pathExtension
      let names = ["pdf": NL("PDF 文档"), "txt": NL("文本文档"), "md": NL("Markdown 文档"), "png": NL("PNG 图像"), "jpg": NL("JPEG 图像"), "jpeg": NL("JPEG 图像"), "heic": NL("HEIC 图像"), "zip": NL("ZIP 压缩文件"), "dmg": NL("磁盘映像"), "mp4": NL("MP4 视频"), "mov": NL("QuickTime 视频"), "mp3": NL("MP3 音频"), "docx": NL("Word 文档"), "xlsx": NL("Excel 工作簿"), "pptx": NL("PowerPoint 演示文稿")]
      return names[fileExtension.lowercased()] ?? (fileExtension.isEmpty ? NL("文件") : NL("{0} 文件", fileExtension.uppercased()))
    }

    let table = Self.currentKindTable()
    if isSymbolicLink {
      return isDirectory ? table.folderLink : table.symlink
    }
    if isDirectory { return isPackage ? table.application : table.folder }
    let ext = Self.fastExtension(of: name)
    if ext.isEmpty { return table.genericFile }
    let lower = ext.lowercased()
    if let known = table.known[lower] { return known }
    return NL("{0} 文件", ext.uppercased())
  }

  public init(
    url: URL,
    name: String,
    isDirectory: Bool,
    isSymbolicLink: Bool,
    isPackage: Bool,
    size: Int64,
    modified: Date?,
    isHidden: Bool,
    created: Date? = nil,
    resourceIdentifier: Data? = nil,
    added: Date? = nil
  ) {
    self.url = url
    self.name = name
    self.isDirectory = isDirectory
    self.isSymbolicLink = isSymbolicLink
    self.isPackage = isPackage
    self.size = size
    self.modified = modified
    self.created = created
    self.resourceIdentifier = resourceIdentifier
    self.added = added
    self.isHidden = isHidden
  }
}

public struct DirectorySnapshot: Sendable {
  public let directory: URL
  public let entries: [FileEntry]
  public let skippedCount: Int
  public let elapsedMilliseconds: Double

  public init(
    directory: URL,
    entries: [FileEntry],
    skippedCount: Int,
    elapsedMilliseconds: Double
  ) {
    self.directory = directory
    self.entries = entries
    self.skippedCount = skippedCount
    self.elapsedMilliseconds = elapsedMilliseconds
  }
}
