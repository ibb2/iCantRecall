//
//  Database.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import GRDB

nonisolated struct AppDatabase {
    private let queue: DatabaseQueue
    let screenshots: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "iCantRecall")) throws {
        let screenshots = directory.appending(path: "Screenshots", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        self.screenshots = screenshots
        queue = try DatabaseQueue(path: directory.appending(path: "iCantRecall.sqlite").path(percentEncoded: false))

        try Self.migrator.migrate(queue)
        try importMissingScreenshots()
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_createScreenshots") { db in
            try db.create(table: "screenshots") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("filename", .text).notNull().unique()
                table.column("capturedAt", .datetime).notNull().indexed()
                table.column("dHash", .integer)
            }
        }
        return migrator
    }

    // ScreenCapture also writes PNGs directly, including after the first migration.
    private func importMissingScreenshots() throws {
        let indexed = try queue.read { db in
            try String.fetchSet(db, sql: "SELECT filename FROM screenshots")
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: screenshots, includingPropertiesForKeys: Array(keys)
        )
        let missing = files.filter {
            $0.pathExtension.lowercased() == "png" && !indexed.contains($0.lastPathComponent)
        }
        guard !missing.isEmpty else { return }

        try queue.write { db in
            let insert = try db.makeStatement(sql: """
                INSERT INTO screenshots (filename, capturedAt) VALUES (?, ?)
                ON CONFLICT(filename) DO NOTHING
                """)
            for file in missing {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isRegularFile == true,
                      let date = values.creationDate ?? values.contentModificationDate else { continue }
                try insert.execute(arguments: [file.lastPathComponent, date])
            }
        }
    }

    func latestScreenshot() throws -> (url: URL, hash: Int64?)? {
        try queue.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT filename, dHash FROM screenshots ORDER BY capturedAt DESC, id DESC LIMIT 1
                """) else { return nil }
            let filename: String = row["filename"]
            return (screenshots.appending(path: filename), row["dHash"])
        }
    }

    func saveScreenshot(png: Data, hash: Int64?, capturedAt: Date) throws {
        let filename = UUID().uuidString + ".png"
        let url = screenshots.appending(path: filename)
        try png.write(to: url, options: .atomic)
        do {
            try queue.write { db in
                try db.execute(sql: "INSERT INTO screenshots (filename, capturedAt, dHash) VALUES (?, ?, ?)",
                               arguments: [filename, capturedAt, hash])
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
