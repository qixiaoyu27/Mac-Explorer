import Foundation
import AppKit
import NetFS
import Darwin

public enum NativeVolumeKind: String, Sendable { case local, network, unknown }
public enum NativeVolumeCapacityState: String, Sendable { case known, partial, unknown, invalid, unavailable }

public struct NativeVolume: Equatable, Sendable {
  public let url: URL
  public let name: String
  public let total: Int64?
  public let free: Int64?
  public let kind: NativeVolumeKind
  public let canEject: Bool
  public let capacityState: NativeVolumeCapacityState
  public var isNetwork: Bool { kind == .network }
  public var path: String { url.path }
  /// Nil means no trustworthy proportion: missing/error, contradictory values, or a zero total.
  public var usedFraction: Double? {
    guard capacityState == .known, let total, total > 0, let free else { return nil }
    return min(1, max(0, 1 - Double(free) / Double(total)))
  }
  public init(url: URL, name: String, total: Int64?, free: Int64?, kind: NativeVolumeKind, canEject: Bool, metadataUnavailable: Bool = false) {
    self.url = url; self.name = name; self.kind = kind; self.canEject = url.path != "/" && canEject
    self.total = metadataUnavailable ? nil : total.flatMap { $0 >= 0 ? $0 : nil }
    self.free = metadataUnavailable ? nil : free.flatMap { $0 >= 0 ? $0 : nil }
    if metadataUnavailable { capacityState = .unavailable }
    else if total.map({ $0 < 0 }) == true || free.map({ $0 < 0 }) == true || (total != nil && free != nil && free! > total!) { capacityState = .invalid }
    else if total != nil && free != nil { capacityState = .known }
    else if total != nil || free != nil { capacityState = .partial }
    else { capacityState = .unknown }
  }
}

struct NativeVolumeAttributes {
  var name: String? = nil
  var total: Int64? = nil
  var free: Int64? = nil
  var local: Bool? = nil
  var ejectable = false
}

/// Per-read dependencies keep errors and missing fields testable without contacting or ejecting a server.
struct NativeVolumeReader {
  var mountedURLs: () -> [URL]?
  var mountKinds: () -> [String: NativeVolumeKind]
  var attributes: (URL) throws -> NativeVolumeAttributes
  static var live: Self {
    let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsLocalKey, .volumeIsEjectableKey, .volumeIsRemovableKey]
    return Self(mountedURLs: { FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) }, mountKinds: {
      // A private buffer is essential: address suggestions and cards can load concurrently.
      var buffer: UnsafeMutablePointer<statfs>?
      let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
      guard count > 0, let buffer else { return [:] }
      defer { Darwin.free(buffer) }
      var result: [String: NativeVolumeKind] = [:]
      for index in 0..<Int(count) {
        var entry = buffer[index]
        let path = withUnsafePointer(to: &entry.f_mntonname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        result[path] = entry.f_flags & UInt32(MNT_LOCAL) == 0 ? .network : .local
      }
      return result
    }, attributes: { url in
      let values = try url.resourceValues(forKeys: keys)
      return NativeVolumeAttributes(name: values.volumeName, total: values.volumeTotalCapacity.map(Int64.init), free: values.volumeAvailableCapacity.map(Int64.init), local: values.volumeIsLocal,
        ejectable: values.volumeIsEjectable == true || values.volumeIsRemovable == true)
    })
  }
}

public enum NativeVolumes {
  public static func list() throws -> [NativeVolume] { try list(using: .live) }
  static func list(using reader: NativeVolumeReader) throws -> [NativeVolume] {
    guard let urls = reader.mountedURLs() else { throw NativeNetwork.failure("无法读取已挂载的磁盘。") }
    let kinds = reader.mountKinds()
    var seen = Set<String>()
    return urls.filter { ($0.path == "/" || $0.path.hasPrefix("/Volumes/")) && seen.insert($0.path).inserted }.map { url in
      let values = try? reader.attributes(url)
      let kind = kinds[url.path] ?? values?.local.map { $0 ? NativeVolumeKind.local : .network } ?? .unknown
      return NativeVolume(url: url, name: values?.name ?? url.lastPathComponent, total: values?.total, free: values?.free, kind: kind,
        canEject: values?.ejectable == true || kind == .network, metadataUnavailable: values == nil)
    }.sorted { a, b in if a.url.path == "/" { return b.url.path != "/" }; if b.url.path == "/" { return false }; return a.name.localizedStandardCompare(b.name) == .orderedAscending }
  }
  public static func eject(_ url: URL) throws -> [NativeVolume] {
    let selected = try ejectable(url, among: list())
    try NSWorkspace.shared.unmountAndEjectDevice(at: selected.url)
    return try list()
  }
  public static func ejectable(_ url: URL, among volumes: [NativeVolume]) throws -> NativeVolume {
    guard url.isFileURL, [nil, "", "localhost"].contains(url.host), url.query == nil, url.fragment == nil, url.path != "/", url.path.hasPrefix("/Volumes/"), url.standardizedFileURL.path == url.path,
      !url.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
      let volume = volumes.first(where: { $0.url.path == url.path && $0.canEject }), volume.url.path != "/" else {
      throw NativeNetwork.failure("此位置不是可推出的已挂载磁盘。")
    }
    return volume
  }
}

struct NativeMountAPI {
  let start: (URL, DispatchQueue, @escaping (Int32, [String]?) -> Void) -> (Int32, UnsafeMutableRawPointer?)
  let cancel: (UnsafeMutableRawPointer) -> Int32
  static let live = NativeMountAPI(start: { url, queue, completion in
    var request: AsyncRequestID?
    let status = NetFSMountURLAsync(url as CFURL, nil, nil, nil, nil, nil, &request, queue) { status, _, mounts in completion(status, mounts as? [String]) }
    return (status, request)
  }, cancel: { NetFSMountURLCancel($0) })
}

// All NetFS state and completions run on one queue, including cancellation before startup.
final class NativeMountRequest: @unchecked Sendable {
  private let queue = DispatchQueue(label: "local.macexplorer.native.smb")
  private let api: NativeMountAPI
  private var continuation: CheckedContinuation<[String]?, Error>?
  private var token: UnsafeMutableRawPointer?
  private var timer: DispatchWorkItem?
  private var cancelled = false
  private var finished = false
  init(api: NativeMountAPI = .live) { self.api = api }
  func run(_ url: URL, timeout: TimeInterval = 120) async throws -> [String]? {
    try await withTaskCancellationHandler(operation: {
      try await withCheckedThrowingContinuation { continuation in
        queue.async {
          self.continuation = continuation
          if self.cancelled || Task.isCancelled { self.complete(.success(nil)); return }
          let (status, token) = self.api.start(url, self.queue) { status, paths in
            if status == -128 { self.complete(.success(nil)) }
            else if status == 0 || (status == EEXIST && paths?.isEmpty == false) { self.complete(.success(paths ?? [])) }
            else { self.complete(.failure(NSError(domain: status > 0 ? NSPOSIXErrorDomain : NSOSStatusErrorDomain, code: Int(status)))) }
          }
          guard !self.finished else { return }
          if status == -128 { self.complete(.success(nil)); return }
          guard status == 0, let token else {
            self.complete(.failure(NSError(domain: status > 0 ? NSPOSIXErrorDomain : NSOSStatusErrorDomain, code: Int(status == 0 ? EIO : status)))); return
          }
          self.token = token
          let timer = DispatchWorkItem { [weak self] in self?.cancel(timedOut: true) }
          self.timer = timer; self.queue.asyncAfter(deadline: .now() + timeout, execute: timer)
        }
      }
    }, onCancel: { self.queue.async { self.cancel(timedOut: false) } })
  }
  private func cancel(timedOut: Bool) {
    guard !finished else { return }; cancelled = true
    guard let token else { return }
    // A failed NetFS cancellation is still pending; only its real completion may release the connection guard.
    guard api.cancel(token) == 0 else { return }
    if timedOut { complete(.failure(NativeNetwork.failure("连接超时，请重试。"))) }
    else { complete(.success(nil)) }
  }
  private func complete(_ result: Result<[String]?, Error>) {
    guard !finished else { return }; finished = true; timer?.cancel(); timer = nil; token = nil
    let continuation = self.continuation; self.continuation = nil; continuation?.resume(with: result)
  }
}

public struct NativeSMBTarget: Equatable, Sendable {
  public let mountURL: URL
  public let subpath: [String]
  public init(mountURL: URL, subpath: [String] = []) {
    self.mountURL = mountURL
    self.subpath = subpath
  }
}

public actor NativeNetwork {
  public static let shared = NativeNetwork()
  public private(set) var isConnecting = false
  public init() {}
  public static func failure(_ message: String) -> NSError { NSError(domain: "MacExplorer.Network", code: 1, userInfo: [NSLocalizedDescriptionKey: NL(message)]) }
  public static func isUNCAddress(_ input: String) -> Bool {
    input.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("\\\\")
  }
  public static func validate(_ input: String) throws -> URL {
    let failure = Self.failure("请输入有效的 SMB 服务器地址，例如 smb://server/share。")
    guard !input.isEmpty, input.utf16.count <= 2048, !input.contains("\\"), !input.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw failure }
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.lowercased().hasPrefix("smb://"), var parts = URLComponents(string: value), parts.scheme?.lowercased() == "smb",
      let host = parts.host, !host.isEmpty, host != ".", host != "..", !host.contains("@"), !host.contains("\\"),
      !host.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }),
      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
      parts.port.map({ (1...65535).contains($0) }) ?? true else { throw failure }
    let authority = String(value.dropFirst(6).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)[0])
    guard !authority.hasSuffix(":"), let path = parts.percentEncodedPath.removingPercentEncoding, !path.contains("\\"),
      !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw failure }
    if host.hasPrefix("[") || host.hasSuffix("]") {
      guard host.hasPrefix("["), host.hasSuffix("]") else { throw failure }
      var address = in6_addr(); guard String(host.dropFirst().dropLast()).withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 else { throw failure }
    }
    if !host.hasPrefix("[") { guard host.rangeOfCharacter(from: CharacterSet(charactersIn: "/:@?#[]%")) == nil else { throw failure } }
    parts.scheme = "smb"
    guard let url = parts.url else { throw failure }; return url
  }
  public static func parseSMBTarget(_ input: String) throws -> NativeSMBTarget {
    let failure = Self.failure("请输入有效的 SMB 服务器地址，例如 smb://server/share 或 \\\\192.168.1.10\\share。")
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.utf16.count <= 2048,
      !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw failure }
    if value.hasPrefix("\\\\") {
      let remainder = value.dropFirst(2)
      guard !remainder.isEmpty, !remainder.hasPrefix("\\"), !remainder.contains("/") else { throw failure }
      var rawParts = remainder.split(separator: "\\", omittingEmptySubsequences: false).map(String.init)
      // Allow a single trailing backslash such as \\192.168.1.10\ or \\192.168.1.10\share\.
      if rawParts.count > 1 && rawParts.last == "" { rawParts.removeLast() }
      guard let hostAuthority = rawParts.first, !hostAuthority.isEmpty,
        hostAuthority != ".", hostAuthority != "..", hostAuthority != "?",
        !hostAuthority.hasSuffix(":"),
        !hostAuthority.contains("@"), !hostAuthority.contains("?"), !hostAuthority.contains("#"), !hostAuthority.contains("%"),
        !hostAuthority.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else {
        throw failure
      }
      let pathParts = Array(rawParts.dropFirst())
      guard pathParts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw failure }
      guard var components = URLComponents(string: "smb://" + hostAuthority),
        components.query == nil, components.fragment == nil, components.user == nil, components.password == nil,
        components.path.isEmpty else {
        throw failure
      }
      if let share = pathParts.first {
        components.path = "/" + share
      }
      guard let rawURL = components.url?.absoluteString else { throw failure }
      do {
        let mountURL = try Self.validate(rawURL)
        return NativeSMBTarget(mountURL: mountURL, subpath: Array(pathParts.dropFirst()))
      } catch {
        throw failure
      }
    }
    do {
      return NativeSMBTarget(mountURL: try Self.validate(value), subpath: [])
    } catch {
      throw failure
    }
  }
  public static func resolveSubpath(_ components: [String], inside mountRoot: URL) throws -> URL {
    guard !components.isEmpty else { return mountRoot }
    let rootReal = mountRoot.resolvingSymlinksInPath().standardizedFileURL
    let rootPrefix = rootReal.path.hasSuffix("/") ? rootReal.path : rootReal.path + "/"
    var current = mountRoot
    for part in components {
      guard !part.isEmpty, part != ".", part != "..", !part.contains("/"), !part.contains("\\"),
        !part.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
        throw failure("共享路径无效。")
      }
      current = current.appendingPathComponent(part)
      let resolved = current.resolvingSymlinksInPath().standardizedFileURL.path
      guard resolved == rootReal.path || resolved.hasPrefix(rootPrefix) else {
        throw failure("共享路径超出挂载目录范围。")
      }
    }
    guard FileManager.default.fileExists(atPath: current.path) else {
      throw failure("共享目录中找不到指定路径。")
    }
    return current.standardizedFileURL
  }
  public func connection(_ input: String) async throws -> URL? {
    try await connect(input) { url in try await NativeMountRequest().run(url) }
  }
  public func connectionTarget(_ input: String) async throws -> (mountURL: URL, destination: URL)? {
    try await connectTarget(input) { url in try await NativeMountRequest().run(url) }
  }
  func connectTarget(_ input: String, mount: @escaping (URL) async throws -> [String]?) async throws -> (mountURL: URL, destination: URL)? {
    let target = try Self.parseSMBTarget(input)
    guard let mounted = try await connect(target.mountURL.absoluteString, mount: mount) else { return nil }
    let destination = try Self.resolveSubpath(target.subpath, inside: mounted)
    return (target.mountURL, destination)
  }
  // The injected mount operation keeps concurrency checks testable without contacting a real server.
  func connect(_ input: String, mount: @escaping (URL) async throws -> [String]?) async throws -> URL? {
    let url = try Self.validate(input)
    guard !isConnecting else { throw Self.failure("正在连接服务器，请稍候。") }
    isConnecting = true; defer { isConnecting = false }
    guard let paths = try await mount(url) else { return nil }
    return try Self.mountedDirectory(paths)
  }
  public static func mountedDirectory(_ paths: [String]) throws -> URL {
    guard !paths.isEmpty, paths.count <= 1024 else { throw failure("系统未返回已挂载的共享目录。") }
    for path in paths {
      guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw failure("系统返回的共享目录无效。") }
      let url = URL(fileURLWithPath: path)
      guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
      return url
    }
    throw failure("系统未返回已挂载的共享目录。")
  }
}
