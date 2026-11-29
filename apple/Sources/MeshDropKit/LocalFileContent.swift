import Foundation
import UniformTypeIdentifiers

public enum FileRenderCategory: Sendable, Equatable {
    case image
    case video
    case audio
    case pdf
    case markdown
    case codeOrText
    case other
}

public enum LocalFileContent {
    public static func readableURL(_ url: URL?) -> URL? {
        guard let url = restoredURL(url), url.isFileURL,
              FileManager.default.isReadableFile(atPath: url.path),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return url
    }

    static func restoredURL(_ url: URL?) -> URL? {
        #if os(iOS)
        return url.map { rebasedURL($0, container: URL(fileURLWithPath: NSHomeDirectory())) }
        #else
        return url
        #endif
    }

    // iOS changes the data-container UUID on app updates; only rebase app-owned paths.
    static func rebasedURL(_ url: URL, container: URL) -> URL {
        guard url.isFileURL else { return url }
        let parts = url.standardizedFileURL.pathComponents
        let prefix = ["/", "private", "var", "mobile", "Containers", "Data", "Application"]
        let shortPrefix = ["/", "var", "mobile", "Containers", "Data", "Application"]
        let rootCount: Int
        if parts.starts(with: prefix) { rootCount = prefix.count }
        else if parts.starts(with: shortPrefix) { rootCount = shortPrefix.count }
        else { return url }
        guard parts.count > rootCount + 1,
              UUID(uuidString: parts[rootCount]) != nil,
              ["Documents", "Library", "tmp"].contains(parts[rootCount + 1]) else { return url }
        return parts.dropFirst(rootCount + 1).reduce(container) { $0.appendingPathComponent($1) }
    }

    static func retainTemporaryAttachment(_ url: URL, id: UUID) throws -> URL {
        #if os(iOS)
        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                 appropriateFor: nil, create: true)
        return try retainTemporaryAttachment(url, id: id, temporaryDirectory: fm.temporaryDirectory,
                                             attachmentsDirectory: support.appendingPathComponent("MeshDrop/Attachments"))
        #else
        return url
        #endif
    }

    static func retainTemporaryAttachment(_ url: URL, id: UUID, temporaryDirectory: URL,
                                           attachmentsDirectory: URL) throws -> URL {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let temporaryPath = temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        guard url.isFileURL, path.hasPrefix(temporaryPath) else { return url }
        let fm = FileManager.default
        let directory = attachmentsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent(url.lastPathComponent)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: destination.path) { try fm.moveItem(at: url, to: destination) }
        return destination
    }

    public static func category(name: String, url: URL? = nil) -> FileRenderCategory {
        let ext = ((url?.pathExtension.isEmpty == false ? url?.pathExtension : nil)
                   ?? (name as NSString).pathExtension).lowercased()
        if ["md", "markdown"].contains(ext) { return .markdown }
        if ext == "pdf" { return .pdf }
        if ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext) { return .video }
        if ["mp3", "m4a", "wav", "aac", "flac", "ogg", "opus", "caf"].contains(ext) { return .audio }
        if ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "svg", "bmp", "tiff"].contains(ext) { return .image }
        if ["txt", "json", "jsonl", "csv", "tsv", "log", "yaml", "yml", "toml", "xml", "ini", "conf",
            "swift", "kt", "kts", "rs", "ts", "tsx", "js", "jsx", "py", "go", "c", "cpp", "h", "cs",
            "html", "css", "sh", "zsh", "sql"].contains(ext) {
            return .codeOrText
        }
        if let type = ext.isEmpty ? nil : UTType(filenameExtension: ext) {
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .pdf) { return .pdf }
            if type.conforms(to: .plainText) || type.conforms(to: .sourceCode) || type.conforms(to: .json) {
                return .codeOrText
            }
        }
        return .other
    }

    public static func isVideo(name: String) -> Bool {
        category(name: name) == .video || UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .movie) == true
    }

    public static func isAudio(name: String) -> Bool {
        category(name: name) == .audio
    }

    public static func isPDF(name: String) -> Bool {
        category(name: name) == .pdf
    }

    public static func textSnippet(_ url: URL?, maxBytes: Int = 256_000) -> String? {
        guard let file = readableURL(url),
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func markdownText(_ url: URL) -> String? {
        guard ["md", "markdown"].contains(url.pathExtension.lowercased()),
              let file = readableURL(url),
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 512_001), data.count <= 512_000 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
