import Foundation
import SQLite3

enum HistoryError: LocalizedError {
    case database(String), missing, tooLarge, duplicate, invalid

    var errorDescription: String? {
        switch self {
        case .database(let message): "History database error. \(message)"
        case .missing: "This clip is no longer available."
        case .tooLarge: "This clip exceeds the 32 MB size limit."
        case .duplicate: "That clip or board already exists."
        case .invalid: "Can't save an empty clip or board."
        }
    }
}

private enum Value {
    case text(String), blob(Data), number(Double), integer(Int), null
}

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private struct Row {
    let statement: OpaquePointer

    func string(_ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, column))), as: UTF8.self)
    }

    func integer(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
    func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }

    func data(_ column: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}

/// One connection, serialized by its owner. Keep large representations out of the browsing query.
final class History {
    private let db: OpaquePointer
    var retention: Retention

    static func local() throws -> History {
        let files = FileManager.default
        var folder = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                   appropriateFor: nil, create: true).appendingPathComponent("Clipdeck", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        return try History(path: folder.appendingPathComponent("history.sqlite3").path)
    }

    init(path: String = ":memory:", retention: Retention = Retention()) throws {
        self.retention = retention
        var pointer: OpaquePointer?
        guard sqlite3_open(path, &pointer) == SQLITE_OK, let pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "Cannot open local history."
            sqlite3_close(pointer)
            throw HistoryError.database(message)
        }
        db = pointer
        sqlite3_busy_timeout(db, 1500)
        if path != ":memory:" {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
        try run("PRAGMA foreign_keys = ON")
        try run("PRAGMA secure_delete = ON")
        try run("PRAGMA temp_store = MEMORY")
        try run("""
            CREATE TABLE IF NOT EXISTS boards (
                id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE UNIQUE, color INTEGER NOT NULL
            )
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS clips (
                id TEXT PRIMARY KEY, digest BLOB NOT NULL UNIQUE, date REAL NOT NULL,
                app TEXT NOT NULL, bundle TEXT NOT NULL, kind TEXT NOT NULL,
                summary TEXT NOT NULL, detail TEXT NOT NULL, pinned INTEGER NOT NULL DEFAULT 0,
                board TEXT REFERENCES boards(id) ON DELETE SET NULL,
                size INTEGER NOT NULL, search TEXT NOT NULL, payload BLOB NOT NULL
            )
            """)
        try run("CREATE INDEX IF NOT EXISTS newest ON clips(date DESC)")
    }

    deinit { sqlite3_close(db) }

    private func run(_ sql: String, _ values: [Value] = [], row: (Row) throws -> Void = { _ in }) throws {
        func check(_ status: Int32) throws {
            if status == SQLITE_CONSTRAINT { throw HistoryError.duplicate }
            if status != SQLITE_OK { throw HistoryError.database(String(cString: sqlite3_errmsg(db))) }
        }
        var query: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &query, nil))
        guard let query else { throw HistoryError.database("Empty statement.") }
        defer { sqlite3_finalize(query) }
        for (offset, value) in values.enumerated() {
            let i = Int32(offset + 1)
            switch value {
            case .text(let s): try check(sqlite3_bind_text(query, i, s, Int32(s.utf8.count), transient))
            case .number(let n): try check(sqlite3_bind_double(query, i, n))
            case .integer(let n): try check(sqlite3_bind_int64(query, i, Int64(n)))
            case .blob(let data):
                try data.withUnsafeBytes {
                    try check(sqlite3_bind_blob(query, i, $0.baseAddress, Int32($0.count), transient))
                }
            case .null: try check(sqlite3_bind_null(query, i))
            }
        }
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { return }
            if status != SQLITE_ROW { try check(status) }
            try row(Row(statement: query))
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func clips(matching query: String = "") throws -> [Clip] {
        let terms = query.searchKey.split(whereSeparator: \.isWhitespace).prefix(32)
        let conditions = terms.map { _ in "instr(search, ?) > 0" }.joined(separator: " AND ")
        var clips: [Clip] = []
        try run("""
            SELECT id, kind, summary, detail, date, app, bundle, pinned, board FROM clips
            \(terms.isEmpty ? "" : "WHERE " + conditions) ORDER BY date DESC, rowid DESC
            """, terms.map { .text(String($0)) }) { r in
                guard let kind = Kind(rawValue: r.string(1)) else { return }
                let board = r.string(8)
                clips.append(Clip(id: r.string(0), kind: kind, summary: r.string(2), detail: r.string(3),
                                  date: Date(timeIntervalSince1970: r.number(4)),
                                  origin: Origin(name: r.string(5), bundleID: r.string(6)),
                                  pinned: r.integer(7) != 0, boardID: board.isEmpty ? nil : board))
            }
        return clips
    }

    func payload(for id: String) throws -> Payload {
        var result: Payload?
        try run("SELECT payload FROM clips WHERE id = ?", [.text(id)]) {
            result = try PropertyListDecoder().decode(Payload.self, from: $0.data(0))
        }
        guard let result else { throw HistoryError.missing }
        return result
    }

    @discardableResult
    func save(_ payload: Payload, from origin: Origin, at date: Date = Date(),
              replacing id: String? = nil, pinTo board: String? = nil) throws -> String {
        try store(payload, from: origin, at: date, replacing: id, pinTo: board, dictationID: nil)
    }

    @discardableResult
    func saveDictation(_ dictation: DictationImport) throws -> String {
        guard !dictation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HistoryError.invalid }
        return try store(Payload(text: dictation.text), from: DictationImport.origin, at: dictation.date,
                         replacing: nil, pinTo: nil, dictationID: dictation.id)
    }

    private func store(_ payload: Payload, from origin: Origin, at date: Date,
                       replacing id: String?, pinTo board: String?, dictationID: UUID?) throws -> String {
        let plain = payload.plain
        guard !plain.isEmpty || payload.imageData != nil else { throw HistoryError.invalid }
        let encoded = try PropertyListEncoder().encode(payload)
        guard encoded.count <= Payload.maxBytes else { throw HistoryError.tooLarge }
        let kind = payload.kind
        // Keep repetitions as individual dictations. Re-importing the same
        // turn is idempotent and never moves a matching clip from another board.
        let digest = dictationID.map { Data("mikrofon:\($0.uuidString)".utf8) } ?? payload.digest
        let summary = payload.files.isEmpty ? String(payload.text.prefix(2048)) :
            payload.files.prefix(8).map(\.lastPathComponent).joined(separator: "\n")
        let search = [origin.name, kind.rawValue, plain].joined(separator: " ").searchKey
        let fields: [Value] = [.blob(digest), .number(date.timeIntervalSince1970), .text(origin.name),
                                .text(origin.bundleID), .text(kind.rawValue), .text(summary), .text(payload.detail),
                                .integer(encoded.count), .text(search), .blob(encoded)]
        var saved = id ?? dictationID?.uuidString ?? UUID().uuidString
        try transaction {
            if dictationID != nil {
                try run("""
                    INSERT INTO boards (id,name,color) VALUES (?, 'Microphone', 1)
                    ON CONFLICT(name) DO NOTHING
                    """, [.text(UUID().uuidString)])
                try run("""
                    INSERT INTO clips (digest,date,app,bundle,kind,summary,detail,size,search,payload,id,pinned,board)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,1,(SELECT id FROM boards WHERE name='Microphone'))
                    ON CONFLICT(id) DO NOTHING
                    """, fields + [.text(saved)])
                // Pinned imports never consume the retention budget. Running
                // prune here could apply the helper's defaults to the user's data.
                return
            }
            if let id {
                try run("""
                    UPDATE clips SET digest=?, date=?, app=?, bundle=?, kind=?, summary=?, detail=?,
                    size=?, search=?, payload=? WHERE id=?
                    """, fields + [.text(id)])
                if sqlite3_changes(db) == 0 { throw HistoryError.missing }
            } else {
                try run("""
                    INSERT INTO clips (digest,date,app,bundle,kind,summary,detail,size,search,payload,id)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?)
                    ON CONFLICT(digest) DO UPDATE SET date=excluded.date, app=excluded.app,
                        bundle=excluded.bundle, size=excluded.size, search=excluded.search, payload=excluded.payload
                    RETURNING id
                    """, fields + [.text(saved)]) { saved = $0.string(0) }
            }
            if let board { try pin([saved], to: board) }
            try prune(now: date)
        }
        return saved
    }

    func prune(now: Date = Date()) throws {
        if retention.days > 0 {
            let cutoff = now.addingTimeInterval(-Double(retention.days) * 86400)
            try run("DELETE FROM clips WHERE pinned=0 AND date < ?", [.number(cutoff.timeIntervalSince1970)])
        }
        try run("""
            DELETE FROM clips WHERE rowid IN (
                SELECT rid FROM (
                    SELECT rowid AS rid, row_number() OVER w AS position, sum(size) OVER w AS total
                    FROM clips WHERE pinned=0 WINDOW w AS (ORDER BY date DESC, rowid DESC)
                ) WHERE position > ? OR total > ?
            )
            """, [.integer(retention.count), .integer(retention.bytes)])
    }

    func pin(_ ids: [String], to board: String? = nil, pinned: Bool = true) throws {
        guard !ids.isEmpty else { return }
        let marks = ids.map { _ in "?" }.joined(separator: ",")
        let target: Value = pinned ? board.map(Value.text) ?? .null : .null
        try run("UPDATE clips SET pinned=?, board=? WHERE id IN (\(marks))",
                [.integer(pinned ? 1 : 0), target] + ids.map(Value.text))
        if !pinned { try prune() }
    }

    func delete(_ ids: [String]) throws {
        guard !ids.isEmpty else { return }
        try run("DELETE FROM clips WHERE id IN (\(ids.map { _ in "?" }.joined(separator: ",")))", ids.map(Value.text))
    }

    func clearUnpinned() throws { try run("DELETE FROM clips WHERE pinned=0") }

    func boards() throws -> [Board] {
        var result: [Board] = []
        try run("SELECT id, name, color FROM boards ORDER BY rowid") {
            result.append(Board(id: $0.string(0), name: $0.string(1), color: $0.integer(2)))
        }
        return result
    }

    @discardableResult
    func saveBoard(_ name: String, color: Int, id: String = UUID().uuidString) throws -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw HistoryError.invalid }
        try run("""
            INSERT INTO boards (id,name,color) VALUES (?,?,?)
            ON CONFLICT(id) DO UPDATE SET name=excluded.name, color=excluded.color
            """, [.text(id), .text(title), .integer(color)])
        return id
    }

    func removeBoard(_ id: String) throws { try run("DELETE FROM boards WHERE id=?", [.text(id)]) }
}
