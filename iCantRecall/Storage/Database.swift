//
//  Database.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import GRDB

nonisolated struct AppDatabase {
    static let shared: Result<AppDatabase, Error> = Result {
        try AppDatabase()
    }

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
                table.column("lastSeenAt", .datetime).notNull()
                table.column("dHash", .integer)
            }
        }
        migrator.registerMigration("v2_screenshotHistory") { db in
            // Early v1 databases predate lastSeenAt.
            if try !db.columns(in: "screenshots").contains(where: { $0.name == "lastSeenAt" }) {
                try db.alter(table: "screenshots") { table in
                    table.add(column: "lastSeenAt", .datetime)
                }
                try db.execute(sql: "UPDATE screenshots SET lastSeenAt = capturedAt")
            }
            // The original capture code used zero as a placeholder for the first image.
            try db.execute(sql: """
                UPDATE screenshots SET dHash = NULL
                WHERE id = (SELECT MIN(id) FROM screenshots) AND dHash = 0
                """)
        }
        migrator.registerMigration("v3_screenshotTranscripts") { db in
            try db.alter(table: "screenshots") { table in
                table.add(column: "transcript", .text)
            }
        }
        migrator.registerMigration("v4_transcriptSearch") { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE screenshotFTS USING fts5(
                    transcript, content='screenshots', content_rowid='id'
                );

                CREATE TRIGGER screenshots_fts_insert AFTER INSERT ON screenshots BEGIN
                    INSERT INTO screenshotFTS(rowid, transcript) VALUES (NEW.id, NEW.transcript);
                END;

                CREATE TRIGGER screenshots_fts_update AFTER UPDATE OF transcript, id ON screenshots
                WHEN OLD.transcript IS NOT NEW.transcript OR OLD.id != NEW.id BEGIN
                    INSERT INTO screenshotFTS(screenshotFTS, rowid, transcript)
                    VALUES ('delete', OLD.id, OLD.transcript);
                    INSERT INTO screenshotFTS(rowid, transcript) VALUES (NEW.id, NEW.transcript);
                END;

                INSERT INTO screenshotFTS(screenshotFTS) VALUES ('rebuild');
                """)
        }
        return migrator
    }

    private func importMissingScreenshots() throws {
        let indexed = try queue.read { db in
            try String.fetchSet(db, sql: "SELECT filename FROM screenshots")
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: screenshots, includingPropertiesForKeys: Array(keys)
        )
        let missing = files.filter {
            ["png", "heic"].contains($0.pathExtension.lowercased()) && !indexed.contains($0.lastPathComponent)
        }
        guard !missing.isEmpty else { return }

        try queue.write { db in
            let insert = try db.makeStatement(sql: """
                INSERT INTO screenshots (filename, capturedAt, lastSeenAt) VALUES (?, ?, ?)
                ON CONFLICT(filename) DO NOTHING
                """)
            for file in missing {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isRegularFile == true,
                      let date = values.creationDate ?? values.contentModificationDate else { continue }
                try insert.execute(arguments: [file.lastPathComponent, date, date])
            }
        }
    }

    struct Screenshot: Identifiable {
        let id: Int64
        let url: URL
        let capturedAt: Date
        let lastSeenAt: Date
        let hash: Int64?
    }

    func allScreenshots(since date: Date? = nil) throws -> [Screenshot] {
        try queue.read { db in
            let filter = date == nil ? "" : "WHERE capturedAt >= ?"
            return try Row.fetchAll(db, sql: """
                SELECT id, filename, capturedAt, lastSeenAt, dHash
                FROM screenshots \(filter) ORDER BY capturedAt DESC, id DESC
                """, arguments: date.map { [$0] } ?? []).map(screenshot)
        }
    }

    private func screenshot(from row: Row) -> Screenshot {
        let filename: String = row["filename"]
        return Screenshot(
            id: row["id"],
            url: screenshots.appending(path: filename),
            capturedAt: row["capturedAt"],
            lastSeenAt: row["lastSeenAt"],
            hash: row["dHash"]
        )
    }

    struct SearchMatch: Identifiable {
        let screenshot: Screenshot
        let foundText: String
        fileprivate let matchedIndices: [Int]
        let exactPhrase: Bool

        var id: Int64 { screenshot.id }
    }

    func search(query: String) throws -> [SearchMatch] {
        try queue.read { db in
            let tokenizer = try db.makeTokenizer(.unicode61())
            let tokens = try tokenizer.tokenize(query: query).map(\.token)
            // FTS normalises case and accents. Keep the spelling the user typed for display.
            var start = query.startIndex
            let displayTokens = tokens.map { token in
                guard let range = query.range(of: token, options: [.caseInsensitive, .diacriticInsensitive],
                                              range: start..<query.endIndex) else { return token }
                start = range.upperBound
                return String(query[range])
            }
            var seen = Set<String>()
            let firstOccurrences = tokens.indices.filter { seen.insert(tokens[$0]).inserted }
            let words = firstOccurrences.map { tokens[$0] }
            guard !words.isEmpty else { return [] }

            // Count distinct query words across the whole capture.
            func matchingIDs(_ phrase: String) throws -> Set<Int64> {
                try Int64.fetchSet(db, sql: "SELECT rowid FROM screenshotFTS WHERE screenshotFTS MATCH ?",
                                   arguments: [phrase])
            }
            let phrase = tokens.joined(separator: " ")
            let phraseIDs = tokens.count > 1 ? try matchingIDs("\"\(phrase)\"") : []
            var hits: [Int64: [Int]] = [:]
            if words.count > 1 {
                for (index, word) in words.enumerated() {
                    try Task.checkCancellation()
                    for id in try matchingIDs("\"\(word)\"") {
                        hits[id, default: []].append(index)
                    }
                }
            }

            let pattern = words.map { "\"\($0)\"" }.joined(separator: " OR ")
            let rows = try Row.fetchCursor(db, sql: """
                SELECT s.id, s.filename, s.capturedAt, s.lastSeenAt, s.dHash
                FROM screenshotFTS JOIN screenshots AS s ON s.id = screenshotFTS.rowid
                WHERE screenshotFTS MATCH ?
                ORDER BY screenshotFTS.rank, s.capturedAt DESC, s.id DESC
                """, arguments: [pattern])
            var results: [SearchMatch] = []
            while let row = try rows.next() {
                try Task.checkCancellation()
                let item = screenshot(from: row)
                let indices = hits[item.id] ?? [0]
                let exact = tokens.count == 1 || phraseIDs.contains(item.id)
                let found = exact ? displayTokens.joined(separator: " ")
                    : indices.map { displayTokens[firstOccurrences[$0]] }.joined(separator: ", ")
                results.append(SearchMatch(screenshot: item, foundText: found, matchedIndices: indices,
                                           exactPhrase: exact))
            }
            // Stable sorting preserves the database's relevance and recency within each tier.
            return results.sorted {
                if $0.exactPhrase != $1.exactPhrase { return $0.exactPhrase }
                if $0.matchedIndices.count != $1.matchedIndices.count {
                    return $0.matchedIndices.count > $1.matchedIndices.count
                }
                return $0.matchedIndices.lexicographicallyPrecedes($1.matchedIndices)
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

    func updateScreenshot(url: URL, hash: Int64, seenAt: Date?) throws {
        try queue.write { db in
            try db.execute(sql: """
                UPDATE screenshots SET dHash = ?, lastSeenAt = COALESCE(?, lastSeenAt)
                WHERE filename = ?
                """, arguments: [hash, seenAt, url.lastPathComponent])
        }
    }

    // nil means OCR is pending. An empty string means no text was found.
    func transcript(for id: Int64) throws -> String? {
        try queue.read { db in
            try String.fetchOne(db, sql: "SELECT transcript FROM screenshots WHERE id = ?", arguments: [id])
        }
    }

    func saveTranscript(_ text: String, for id: Int64) async throws {
        try await queue.write { db in
            try db.execute(sql: "UPDATE screenshots SET transcript = ? WHERE id = ?", arguments: [text, id])
        }
    }

    func backfillTranscripts() async throws {
        let ocr = OCRService()
        var lastID: Int64 = 0
        while true {
            try Task.checkCancellation()
            let batch = try await queue.read { [lastID] db in
                try Row.fetchAll(db, sql: """
                    SELECT id, filename FROM screenshots
                    WHERE transcript IS NULL AND id > ? ORDER BY id LIMIT 100
                    """, arguments: [lastID]).map { row -> (id: Int64, filename: String) in
                        (row["id"], row["filename"])
                    }
            }
            guard !batch.isEmpty else { return }

            for item in batch {
                try Task.checkCancellation()
                lastID = item.id
                let text: String
                do {
                    text = try await ocr.extractText(from: screenshots.appending(path: item.filename))
                } catch {
                    try Task.checkCancellation()
                    print("OCR failed for \(item.filename): \(error)")
                    continue
                }
                try await saveTranscript(text, for: item.id)
            }
        }
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        return formatter
    }()

    func saveScreenshot(png: Data, hash: Int64?, capturedAt: Date) throws -> Int64 {
        let stem = "screenshot-\(Self.timestamp.string(from: capturedAt))"
        var url = screenshots.appending(path: "\(stem).png")
        var suffix = 0
        while true {
            do {
                try png.write(to: url, options: .withoutOverwriting)
                break
            } catch CocoaError.fileWriteFileExists {
                suffix += 1
                url = screenshots.appending(path: "\(stem)-\(suffix).png")
            }
        }
        let filename = url.lastPathComponent
        do {
            let id = try queue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO screenshots (filename, capturedAt, lastSeenAt, dHash)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [filename, capturedAt, capturedAt, hash]
                )
                return db.lastInsertedRowID
            }
            print("Screenshot saved to \(url.path(percentEncoded: false))")
            return id
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
