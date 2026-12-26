// What other apps give to this one. Compiled into the app and into its share
// extension, by both Xcode projects.
import Foundation
import UniformTypeIdentifiers

/// The folder that the share extension and the app both can reach. Each thing
/// shared is a folder in there: numbered folders with one file each, and
/// text.txt.
enum Handover {
  /// The extension's own name is the app's with ".share" after it.
  static let app = (Bundle.main.bundleIdentifier ?? "").replacingOccurrences(of: ".share", with: "")
  /// Opens the app.
  static let link = URL(string: "\(app):shared")!

  private static let files = FileManager.default
  private static var folder: URL? {
    files.containerURL(forSecurityApplicationGroupIdentifier: "group.\(app)")?.appendingPathComponent("shared")
  }

  /// A folder to fill, that the app doesn't see until it is ready.
  static func begin() -> URL? {
    // The time comes first, for the order.
    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).part"
    guard let new = folder?.appendingPathComponent(name),
      (try? files.createDirectory(at: new, withIntermediateDirectories: true)) != nil
    else { return nil }
    return new
  }

  static func ready(_ part: URL) -> Bool {
    (try? files.moveItem(at: part, to: part.deletingPathExtension())) != nil
  }

  /// What is ready for the app, the oldest first.
  static func waiting() -> [URL] {
    let all = folder.flatMap { try? files.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
    // Some were given up halfway.
    for part in all where part.pathExtension == "part" {
      let made = (try? files.attributesOfItem(atPath: part.path))?[.creationDate] as? Date
      if let made, made < Date(timeIntervalSinceNow: -24 * 3600) { try? files.removeItem(at: part) }
    }
    return all.filter { $0.pathExtension != "part" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
  }
}

extension NSItemProvider {
  /// The type to load it as when it is a file: nil for a link or a piece of
  /// text. The best type comes first; a link has its address as text as well.
  var file: UTType? {
    guard let type = registeredTypeIdentifiers.lazy.compactMap({ UTType($0) }).first(where: { $0.conforms(to: .data) && $0 != .fileURL }),
      !type.conforms(to: .url)
    else { return nil }
    return type.conforms(to: .text) && type != .vCard && suggestedName == nil ? nil : type
  }

  /// Copies it into a folder that is made for it, so that it keeps its name.
  /// Says where it is, on any thread.
  func copy(_ type: UTType, into folder: URL, done: @escaping (URL?) -> Void) {
    // The file it gives is gone after this.
    loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in done(url.flatMap { Self.copy($0, into: folder) }) }
  }

  static func copy(_ url: URL, into folder: URL) -> URL? {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
    let copy = folder.appendingPathComponent(url.lastPathComponent)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: url, to: copy)
      return copy
    } catch {
      return nil
    }
  }
}
