//
//  PastedFile.swift
//  GeoPeek
//
//  The temporary file behind one paste. Each paste has its own folder, so
//  two pastes never share a window. The folder is removed when its window
//  moves on or closes. Folders left by a crash go at the next launch.
//

import Foundation

enum PastedFile {
    private static let folderPrefix = "GeoPeek-"
    private static let fileNames: Set<String> = ["Pasted.geojson", "Pasted.json"]

    static func write(_ data: Data,
                      isGeoJSON: Bool,
                      in root: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let folder = root.appendingPathComponent(folderPrefix + UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent(isGeoJSON ? "Pasted.geojson" : "Pasted.json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return file
    }

    /// Removes the folder of a file `write` returned. Any other URL is left alone.
    static func remove(_ file: URL) {
        let folder = file.deletingLastPathComponent()
        guard fileNames.contains(file.lastPathComponent), isPasteFolder(folder) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Removes every paste folder in `root`. The caller makes sure no window
    /// is still using one.
    static func removeAll(in root: URL = FileManager.default.temporaryDirectory) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where isPasteFolder(folder) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// `GeoPeek-<UUID>` holding nothing but a pasted file.
    private static func isPasteFolder(_ folder: URL) -> Bool {
        let name = folder.lastPathComponent
        guard name.hasPrefix(folderPrefix),
              UUID(uuidString: String(name.dropFirst(folderPrefix.count))) != nil,
              let contents = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        return fileNames.isSuperset(of: contents)
    }
}
