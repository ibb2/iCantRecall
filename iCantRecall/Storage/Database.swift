//
//  Database.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 19/12/2026.
//

import Foundation
import SQLiteData
import SQLiteVecData

@Table("screenshots")
nonisolated private struct ScreenshotRecord {
    let id: Int64
    let filename: String
    let capturedAt: Date
    var lastSeenAt: Date
    var dHash: Int64?
    var transcript: String?
    var appName: String?
    var bundleIdentifier: String?
    var windowTitle: String?
    var websiteUrl: String?
    var websiteDomain: String?
    var documentPath: String?
    var displayID: Int
}

@Table("screenshotFTS")
nonisolated private struct TranscriptIndex: FTS5 {
    let rowid: Int64
    let transcript: String?
}

// Keep OCR text out of timeline and search result rows.
@Selection
nonisolated private struct ScreenshotMetadata {
    let id: Int64
    let filename: String
    let capturedAt: Date
    let lastSeenAt: Date
    let dHash: Int64?
}

private extension ScreenshotRecord.TableColumns {
    nonisolated var metadata: ScreenshotMetadata.Columns {
        ScreenshotMetadata.Columns(id: id, filename: filename, capturedAt: capturedAt,
                                   lastSeenAt: lastSeenAt, dHash: dHash)
    }
}

nonisolated struct AppDatabase {
    static let shared: Result<AppDatabase, Error> = Result {
        try AppDatabase()
    }

    private let database: any DatabaseWriter
    let screenshots: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "iCantRecall")) throws {
        let screenshots = directory.appending(path: "Screenshots", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        self.screenshots = screenshots
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.loadSQLiteVecExtension()
        }
        database = try SQLiteData.defaultDatabase(
            path: directory.appending(path: "iCantRecall.sqlite").path(percentEncoded: false),
            configuration: configuration
        )

        try Self.migrator.migrate(database)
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
        migrator.registerMigration("v5_semanticSearch") { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE passageVectors USING vec0(
                    embedding FLOAT[512] distance_metric=cosine
                );
                CREATE TABLE passages (
                    id INTEGER PRIMARY KEY,
                    screenshotID INTEGER NOT NULL REFERENCES screenshots(id) ON DELETE CASCADE
                );
                CREATE INDEX passagesByScreenshot ON passages(screenshotID);

                CREATE TRIGGER invalidatePassages AFTER UPDATE OF transcript ON screenshots
                WHEN OLD.transcript IS NOT NEW.transcript BEGIN
                    DELETE FROM passages WHERE screenshotID = OLD.id;
                END;
                CREATE TRIGGER deletePassageVector AFTER DELETE ON passages BEGIN
                    DELETE FROM passageVectors WHERE rowid = OLD.id;
                END;
                """)
        }
        migrator.registerMigration("v6_miniLM") { db in
            // The previous model used a different vector space. Rebuild from existing OCR.
            try db.execute(sql: """
                DROP TRIGGER deletePassageVector;
                DELETE FROM passages;
                DROP TABLE passageVectors;
                CREATE VIRTUAL TABLE passageVectors USING vec0(
                    embedding FLOAT[384] distance_metric=cosine
                );
                CREATE TRIGGER deletePassageVector AFTER DELETE ON passages BEGIN
                    DELETE FROM passageVectors WHERE rowid = OLD.id;
                END;
                """)
        }
        migrator.registerMigration("v7_mobileCLIPS0") { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE imageVectors USING vec0(
                    embedding FLOAT[512] distance_metric=cosine
                );
                CREATE TRIGGER deleteImageVector AFTER DELETE ON screenshots BEGIN
                    DELETE FROM imageVectors WHERE rowid = OLD.id;
                END;
                """)
        }
        migrator.registerMigration("v8_captureContext") { db in
            try db.alter(table: "screenshots") { table in
                table.add(column: "appName", .text)
                table.add(column: "bundleIdentifier", .text).indexed()
                table.add(column: "windowTitle", .text)
                table.add(column: "websiteURL", .text)
                table.add(column: "websiteDomain", .text).indexed()
                table.add(column: "documentPath", .text)
                table.add(column: "displayID", .integer)
            }
        }
        return migrator
    }

    private func importMissingScreenshots() throws {
        let indexed = try database.read { db in
            try Set(ScreenshotRecord.select(\.filename).fetchAll(db))
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: screenshots, includingPropertiesForKeys: Array(keys)
        )
        let missing = files.filter {
            ["png", "heic"].contains($0.pathExtension.lowercased()) && !indexed.contains($0.lastPathComponent)
        }
        guard !missing.isEmpty else { return }

        try database.write { db in
            for file in missing {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isRegularFile == true,
                      let date = values.creationDate ?? values.contentModificationDate else { continue }
                try #sql("""
                    INSERT INTO screenshots (filename, capturedAt, lastSeenAt)
                    VALUES (\(bind: file.lastPathComponent), \(bind: date), \(bind: date))
                    ON CONFLICT(filename) DO NOTHING
                    """).execute(db)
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
        try database.read { db in
            try ScreenshotRecord
                .where { if let date { $0.capturedAt >= date } }
                .order { ($0.capturedAt.desc(), $0.id.desc()) }
                .select { $0.metadata }
                .fetchAll(db)
                .map(screenshot)
        }
    }

    private func screenshot(from row: ScreenshotMetadata) -> Screenshot {
        Screenshot(id: row.id, url: screenshots.appending(path: row.filename),
                   capturedAt: row.capturedAt, lastSeenAt: row.lastSeenAt, hash: row.dHash)
    }

    struct SearchMatch: Identifiable {
        let screenshot: Screenshot
        let foundText: String
        fileprivate let matchedIndices: [Int]
        let exactPhrase: Bool

        var id: Int64 { screenshot.id }
        var isVisual = false
        var isSemantic: Bool { matchedIndices.isEmpty && !isVisual }
    }

    func visualSearch(query: String, minimumSimilarity: Double = -1) async throws -> [SearchMatch] {
        let vector = try await MobileCLIPQuery.shared.vector(for: query)
        try Task.checkCancellation()
        return try await database.read { db in
            let rows = try #sql("""
                WITH nearest AS MATERIALIZED (
                    SELECT rowid, distance FROM imageVectors
                    WHERE embedding MATCH \(bind: vector) AND k = 20
                )
                SELECT s.id, s.filename, s.capturedAt, s.lastSeenAt, s.dHash
                FROM nearest n JOIN screenshots s ON s.id = n.rowid
                WHERE n.distance <= \(bind: 1 - minimumSimilarity)
                ORDER BY n.distance, s.capturedAt DESC, s.id DESC
                """, as: ScreenshotMetadata.self).fetchAll(db)
            return rows.map {
                SearchMatch(screenshot: screenshot(from: $0), foundText: query,
                            matchedIndices: [], exactPhrase: false, isVisual: true)
            }
        }
    }

    func textSearch(query: String) throws -> [SearchMatch] {
        try Task.checkCancellation()
        let embedding = TranscriptEmbedding.shared?.query(for: query)
        return try database.read { db in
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
                try Set(TranscriptIndex.where { $0.match(phrase) }.select(\.rowid).fetchAll(db))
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
            let rows = try TranscriptIndex
                .where { $0.match(pattern) }
                .join(ScreenshotRecord.all) { $0.rowid.eq($1.id) }
                .order { ($0.rank, $1.capturedAt.desc(), $1.id.desc()) }
                .select { $1.metadata }
                .fetchCursor(db)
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
            results.sort {
                if $0.exactPhrase != $1.exactPhrase { return $0.exactPhrase }
                if $0.matchedIndices.count != $1.matchedIndices.count {
                    return $0.matchedIndices.count > $1.matchedIndices.count
                }
                return $0.matchedIndices.lexicographicallyPrecedes($1.matchedIndices)
            }
            try Task.checkCancellation()
            var related: [ScreenshotMetadata] = []
            if let embedding {
                do {
                    related = try semanticMatches(embedding, in: db)
                } catch {
                    try Task.checkCancellation()
                    print("Semantic search failed: \(error)")
                }
            }
            // Keep literal hits in query order before related passages.
            let literalIDs = Set(results.map(\.id))
            for row in related where !literalIDs.contains(row.id) {
                results.append(SearchMatch(screenshot: screenshot(from: row), foundText: query,
                                           matchedIndices: [], exactPhrase: false))
            }
            return results
        }
    }

    enum SemanticResults {
        case unavailable
        case matches([SearchMatch], indexed: Int)
    }

    func semanticSearch(query: String) throws -> SemanticResults {
        try Task.checkCancellation()
        guard let embedding = TranscriptEmbedding.shared?.query(for: query) else { return .unavailable }
        return try database.read { db in
            let indexed = try #sql("SELECT COUNT(DISTINCT screenshotID) FROM passages", as: Int.self)
                .fetchOne(db) ?? 0
            try Task.checkCancellation()
            // In Semantic mode, show the nearest results even below the combined search cutoff.
            let rows = try semanticMatches(embedding, in: db, maximumDistance: 2)
            return .matches(rows.map {
                SearchMatch(screenshot: screenshot(from: $0), foundText: query,
                            matchedIndices: [], exactPhrase: false)
            }, indexed: indexed)
        }
    }

    private func semanticMatches(_ query: TranscriptEmbedding.Query, in db: Database,
                                 maximumDistance: Double = 0.63) throws -> [ScreenshotMetadata] {
        // Score only the nearest passages. Group before boosting so a long
        // transcript cannot win just by repeating similar passages.
        let boost: SQLQueryExpression<Double>
        if let terms = query.expandedTerms {
            boost = #sql("""
                CASE WHEN p.screenshotID IN (SELECT rowid FROM screenshotFTS WHERE screenshotFTS MATCH \(bind: terms))
                THEN 0.16 ELSE 0.0 END
                """, as: Double.self)
        } else {
            boost = #sql("0.0", as: Double.self)
        }
        return try #sql("""
            WITH nearest AS MATERIALIZED (
                SELECT rowid, distance FROM passageVectors
                WHERE embedding MATCH \(bind: query.vector) AND k = 160
            ), ranked AS MATERIALIZED (
                SELECT p.screenshotID AS id, MIN(n.distance) - \(boost) AS score
                FROM nearest n JOIN passages p ON p.id = n.rowid
                GROUP BY p.screenshotID
            )
            SELECT s.id, s.filename, s.capturedAt, s.lastSeenAt, s.dHash
            FROM ranked r JOIN screenshots s ON s.id = r.id
            WHERE r.score <= \(bind: maximumDistance)
            ORDER BY r.score, s.capturedAt DESC, s.id DESC
            LIMIT 20
            """, as: ScreenshotMetadata.self).fetchAll(db)
    }

    func latestScreenshot(matching application: Application? = nil) throws -> (url: URL, hash: Int64?)? {
        try database.read { db in
            let latest = try ScreenshotRecord
                .order { ($0.capturedAt.desc(), $0.id.desc()) }
                .limit(1)
                .fetchOne(db)
            guard let latest else { return nil }
            let screenshot = (screenshots.appending(path: latest.filename), latest.dHash)
            guard let application else { return screenshot }
            guard latest.bundleIdentifier == application.bundleIdentifier,
                  latest.displayID == application.displayId else { return nil }

            // Prefer the page URL when available, since a browser may also report a document.
            if latest.websiteUrl != nil || application.websiteUrl != nil {
                guard latest.websiteUrl == application.websiteUrl else { return nil }
            } else {
                guard ApplicationMonitor.documentPath(latest.documentPath) == application.documentPath else { return nil }
            }
            return screenshot
        }
    }

    func updateScreenshot(url: URL, hash: Int64, seenAt: Date?) throws {
        try database.write { db in
            try ScreenshotRecord.where { $0.filename.eq(url.lastPathComponent) }
                .update {
                    $0.dHash = #bind(hash)
                    if let seenAt { $0.lastSeenAt = #bind(seenAt) }
                }
                .execute(db)
        }
    }

    // nil means OCR is pending. An empty string means no text was found.
    func transcript(for id: Int64) throws -> String? {
        try database.read { db in
            try ScreenshotRecord.find(id).select(\.transcript).fetchOne(db) ?? nil
        }
    }

    @concurrent
    func saveTranscript(_ text: String, for id: Int64) async throws {
        try await database.write { db in
            try ScreenshotRecord.find(id).update { $0.transcript = #bind(text) }.execute(db)
        }
        if !text.isEmpty, let model = TranscriptEmbedding.shared {
            try await indexTranscript(text, for: id, using: model)
        }
    }

    private func indexTranscript(_ text: String, for id: Int64, using model: TranscriptEmbedding) async throws {
        do {
            let vectors = try model.passages(in: text)
            guard !vectors.isEmpty else { return }
            try await database.write { db in
                // OCR may have changed or another task may have indexed this capture.
                guard try #sql("""
                    SELECT id FROM screenshots WHERE id = \(bind: id) AND transcript = \(bind: text)
                    AND NOT EXISTS (SELECT 1 FROM passages WHERE screenshotID = screenshots.id)
                    """, as: Int64.self).fetchOne(db) != nil else { return }
                for vector in vectors {
                    try db.execute(sql: "INSERT INTO passages(screenshotID) VALUES (?)", arguments: [id])
                    try db.execute(sql: "INSERT INTO passageVectors(rowid, embedding) VALUES (?, ?)",
                                   arguments: [db.lastInsertedRowID, vector])
                }
            }
        } catch {
            try Task.checkCancellation()
            print("Failed to index screenshot \(id): \(error)")
        }
    }

    @concurrent
    func backfillEmbeddings() async throws {
        guard let model = TranscriptEmbedding.shared else { return }
        var before = Int64.max
        while true {
            try Task.checkCancellation()
            let batch = try await database.read { [before] db in
                try ScreenshotRecord
                    .where {
                        $0.id < before && $0.transcript.neq("")
                        && #sql("NOT EXISTS (SELECT 1 FROM passages WHERE screenshotID = screenshots.id)", as: Bool.self)
                    }
                    .order { $0.id.desc() }
                    .limit(32)
                    .select { ($0.id, $0.transcript) }
                    .fetchAll(db)
            }
            guard !batch.isEmpty else { return }
            for (id, text) in batch {
                before = id
                if let text { try await indexTranscript(text, for: id, using: model) }
            }
        }
    }

    func saveImageEmbedding(_ vector: Data, for id: Int64) async throws {
        try await database.write { db in
            try db.execute(sql: """
                INSERT INTO imageVectors(rowid, embedding)
                SELECT id, ? FROM screenshots WHERE id = ?
                AND NOT EXISTS (SELECT 1 FROM imageVectors WHERE rowid = screenshots.id)
                """, arguments: [vector, id])
        }
    }

    @concurrent
    func backfillImageEmbeddings() async throws {
        var before = Int64.max
        while true {
            try Task.checkCancellation()
            let batch = try await database.read { [before] db in
                try ScreenshotRecord
                    .where {
                        $0.id < before &&
                        #sql("NOT EXISTS (SELECT 1 FROM imageVectors WHERE rowid = screenshots.id)", as: Bool.self)
                    }
                    .order { $0.id.desc() }
                    .limit(32)
                    .select { ($0.id, $0.filename) }
                    .fetchAll(db)
            }
            guard !batch.isEmpty else { return }
            for (id, filename) in batch {
                before = id
                do {
                    let vector = try await ImageEmbedding.shared.encode(file: screenshots.appending(path: filename))
                    try await saveImageEmbedding(vector, for: id)
                } catch {
                    try Task.checkCancellation()
                    print("Image indexing failed for screenshot \(id): \(error)")
                }
            }
        }
    }

    func backfillTranscripts() async throws {
        let ocr = OCRService()
        var lastID: Int64 = 0
        while true {
            try Task.checkCancellation()
            let batch = try await database.read { [lastID] db in
                try ScreenshotRecord
                    .where { $0.transcript.is(nil) && $0.id > lastID }
                    .order(by: \.id)
                    .limit(100)
                    .select { ($0.id, $0.filename) }
                    .fetchAll(db)
            }
            guard !batch.isEmpty else { return }

            for (id, filename) in batch {
                try Task.checkCancellation()
                lastID = id
                let text: String
                do {
                    text = try await ocr.extractText(from: screenshots.appending(path: filename))
                } catch {
                    try Task.checkCancellation()
                    print("OCR failed for \(filename): \(error)")
                    continue
                }
                try await saveTranscript(text, for: id)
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

    func saveScreenshot(png: Data, hash: Int64?, capturedAt: Date, activeApplication: Application) throws -> Int64 {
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
            let id = try database.write { db in
                try ScreenshotRecord.insert {
                    ScreenshotRecord.Draft(filename: filename, capturedAt: capturedAt,
                                           lastSeenAt: capturedAt, dHash: hash, transcript: nil, appName: activeApplication.application, bundleIdentifier: activeApplication.bundleIdentifier, windowTitle: activeApplication.windowTitle, websiteUrl: activeApplication.websiteUrl, websiteDomain: activeApplication.websiteDomain, documentPath: activeApplication.documentPath, displayID: activeApplication.displayId)
                }.execute(db)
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
