import Foundation
import ImageIO

struct Runner: Codable, Identifiable, Sendable {
  let id: String
  let name: String
  let author: String
  let color: Bool
  let frames: [Data]
  let width: Int

  private struct Metadata: Decodable {
    let author: String
    let displayName: [String: String]
    let type: String
  }
  enum Failure: LocalizedError {
    case format, frames
    var errorDescription: String? {
      switch self {
      case .format: "请选择 Runner Gallery 下载的 ZIP 或包含 metadata.json 和 frames 的文件夹。"
      case .frames: "需要 2～30 张从 0 连续编号的同尺寸 PNG，高 36 像素，宽 10～100 像素。"
      }
    }
  }

  // Stream only validated names. Never extract archive paths onto disk.
  private static func unzip(_ url: URL, _ entry: String?) throws -> Data {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    p.arguments = entry.map { ["-p", url.path, $0] } ?? ["-Z1", url.path]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    try p.run()
    let reader = pipe.fileHandleForReading
    defer { try? reader.close() }
    var data = Data()
    while let part = try reader.read(upToCount: 65536), !part.isEmpty {
      data.append(part)
      if data.count > 262144 {
        p.terminate()
        throw Failure.format
      }
    }
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Failure.format }
    return data
  }
  static func load(_ url: URL) throws -> Runner {
    let fm = FileManager.default
    let attributes = try url.resourceValues(forKeys: [
      .isDirectoryKey, .fileSizeKey, .isRegularFileKey,
    ])
    let directory = attributes.isDirectory == true
    let names: [String]
    if directory {
      names = try fm.contentsOfDirectory(atPath: url.appendingPathComponent("frames").path).map {
        "frames/" + $0
      }
    } else {
      guard attributes.isRegularFile == true, (attributes.fileSize ?? 0) < 12_000_000 else {
        throw Failure.format
      }
      names = String(decoding: try unzip(url, nil), as: UTF8.self).split(separator: "\n").map(
        String.init)
    }
    func read(_ name: String) throws -> Data {
      if !directory { return try unzip(url, name) }
      let file = url.appendingPathComponent(name)
      let values = try file.resourceValues(forKeys: [
        .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
      ])
      guard values.isRegularFile == true, values.isSymbolicLink != true,
        (values.fileSize ?? 0) <= 262144
      else { throw Failure.format }
      return try Data(contentsOf: file)
    }
    guard let meta = try? JSONDecoder().decode(Metadata.self, from: read("metadata.json")),
      ["color", "monochrome"].contains(meta.type),
      let title = meta.displayName["zh-Hans"] ?? meta.displayName["en"], !title.isEmpty
    else { throw Failure.format }
    let pngs = names.filter { $0.hasPrefix("frames/") && $0.hasSuffix(".png") }
    guard (2...30).contains(pngs.count),
      let first = pngs.first(where: { $0.hasSuffix("-frame-0.png") })
    else { throw Failure.frames }
    let id = String(first.dropFirst(7).dropLast("-frame-0.png".count))
    guard id.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,99}/) != nil else { throw Failure.frames }
    var width = 0
    var frames = [Data]()
    for i in pngs.indices {
      let path = "frames/\(id)-frame-\(i).png"
      guard pngs.contains(path) else { throw Failure.frames }
      let bytes = try read(path)
      guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
        CGImageSourceGetType(source) as String? == "public.png",
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let w = info[kCGImagePropertyPixelWidth] as? Int, (10...100).contains(w),
        info[kCGImagePropertyPixelHeight] as? Int == 36, i == 0 || width == w,
        CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
      else { throw Failure.frames }
      width = w
      frames.append(bytes)
    }
    return Runner(
      id: id, name: title, author: meta.author, color: meta.type == "color", frames: frames,
      width: width)
  }
}
