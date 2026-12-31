import Foundation
import SQLite3

public struct StoredFrame {
    public let seq: Int64
    public let rootId: String
    public let receivedAt: Int64
    public let mediaType: UInt8
    public let codec: UInt8
    public let sampleRate: Int32
    public let channels: UInt8
    public let durationMs: Int32
    public let rootAt: Int64
    public let liveOrdinal: Int64
    public let flags: UInt8
    public let geoLat: Float
    public let geoLng: Float
    public let payload: Data
    public let uploaded: Int32
}

public final class FrameStore {

    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.anandfactory.anfsdk.framestore")

    public init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let path = docs.appendingPathComponent("anf_relay.db").path

        guard sqlite3_open(path, &db) == SQLITE_OK else { return }
        sqlite3_exec(db, "PRAGMA journal_mode=WAL", nil, nil, nil)

        let sql = """
        CREATE TABLE IF NOT EXISTS frames (
            seq          INTEGER PRIMARY KEY,
            root_id      TEXT NOT NULL,
            received_at  INTEGER NOT NULL,
            media_type   INTEGER NOT NULL,
            codec        INTEGER NOT NULL,
            sample_rate  INTEGER NOT NULL,
            channels     INTEGER NOT NULL,
            duration_ms  INTEGER NOT NULL,
            root_at      INTEGER NOT NULL,
            live_ordinal INTEGER NOT NULL DEFAULT 0,
            flags        INTEGER NOT NULL DEFAULT 0,
            geo_lat      REAL NOT NULL DEFAULT 0,
            geo_lng      REAL NOT NULL DEFAULT 0,
            payload      BLOB NOT NULL,
            uploaded     INTEGER NOT NULL DEFAULT 0,
            cloud_seq    INTEGER
        );
        CREATE INDEX IF NOT EXISTS idx_frames_upload ON frames(uploaded, seq);
        CREATE INDEX IF NOT EXISTS idx_frames_root ON frames(root_id, seq);
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    deinit { sqlite3_close(db) }

    public func close() {
        queue.sync { sqlite3_close(db); db = nil }
    }

    @discardableResult
    public func insertFrame(
        rootId: String, deviceSeq: Int64,
        mediaType: UInt8, codec: UInt8, sampleRate: Int32, channels: UInt8,
        durationMs: Int32, rootAt: Int64, liveOrdinal: Int64, flags: UInt8,
        geoLat: Float, geoLng: Float, payload: Data
    ) -> Int64 {
        queue.sync {
            guard let db = db else { return -1 }
            let sql = """
            INSERT OR IGNORE INTO frames
            (seq, root_id, received_at, media_type, codec, sample_rate, channels,
             duration_ms, root_at, live_ordinal, flags, geo_lat, geo_lng, payload, uploaded)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return -1 }
            defer { sqlite3_finalize(stmt) }

            let now = Int64(Date().timeIntervalSince1970 * 1000)
            sqlite3_bind_int64(stmt, 1, deviceSeq)
            sqlite3_bind_text(stmt, 2, (rootId as NSString).utf8String, -1, nil)
            sqlite3_bind_int64(stmt, 3, now)
            sqlite3_bind_int(stmt, 4, Int32(mediaType))
            sqlite3_bind_int(stmt, 5, Int32(codec))
            sqlite3_bind_int(stmt, 6, sampleRate)
            sqlite3_bind_int(stmt, 7, Int32(channels))
            sqlite3_bind_int(stmt, 8, durationMs)
            sqlite3_bind_int64(stmt, 9, rootAt)
            sqlite3_bind_int64(stmt, 10, liveOrdinal)
            sqlite3_bind_int(stmt, 11, Int32(flags))
            sqlite3_bind_double(stmt, 12, Double(geoLat))
            sqlite3_bind_double(stmt, 13, Double(geoLng))
            _ = payload.withUnsafeBytes { ptr in
                sqlite3_bind_blob(stmt, 14, ptr.baseAddress, Int32(payload.count), nil)
            }

            return sqlite3_step(stmt) == SQLITE_DONE ? deviceSeq : -1
        }
    }

    public func pendingFrames(limit: Int = 50) -> [StoredFrame] {
        queue.sync {
            guard let db = db else { return [] }
            let sql = "SELECT * FROM frames WHERE uploaded = 0 ORDER BY seq ASC LIMIT ?"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_int(stmt, 1, Int32(limit))
            var frames: [StoredFrame] = []
            while sqlite3_step(stmt) == SQLITE_ROW { frames.append(readRow(stmt!)) }
            return frames
        }
    }

    public func markSent(seqs: [Int64]) { updateUploaded(seqs: seqs, value: 1) }
    public func markAcked(seqs: [Int64]) { updateUploaded(seqs: seqs, value: 2) }

    public func highWatermark(rootId: String) -> Int64 {
        queue.sync {
            guard let db = db else { return 0 }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT MAX(seq) FROM frames WHERE root_id = ?", -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, (rootId as NSString).utf8String, -1, nil)
            return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int64(stmt, 0) : 0
        }
    }

    public func pendingCount() -> Int {
        queue.sync {
            guard let db = db else { return 0 }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM frames WHERE uploaded = 0", -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }
            return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
        }
    }

    public func totalCount() -> Int {
        queue.sync {
            guard let db = db else { return 0 }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM frames", -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }
            return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
        }
    }

    public func purgeAcked(olderThanMs: Int64 = 7 * 86400 * 1000) {
        queue.sync {
            guard let db = db else { return }
            let cutoff = Int64(Date().timeIntervalSince1970 * 1000) - olderThanMs
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM frames WHERE uploaded = 2 AND received_at < ?", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, cutoff)
            sqlite3_step(stmt)
        }
    }

    public func purgeStale(maxAgeMs: Int64 = 3600_000) {
        queue.sync {
            guard let db = db else { return }
            let cutoff = Int64(Date().timeIntervalSince1970 * 1000) - maxAgeMs
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM frames WHERE uploaded < 2 AND (received_at < ? OR root_at < ?)", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, cutoff)
            sqlite3_bind_int64(stmt, 2, cutoff)
            sqlite3_step(stmt)
        }
    }

    // MARK: - Private

    private func updateUploaded(seqs: [Int64], value: Int32) {
        guard !seqs.isEmpty else { return }
        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "BEGIN", nil, nil, nil)
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "UPDATE frames SET uploaded = ? WHERE seq = ?", -1, &stmt, nil) == SQLITE_OK else {
                sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
                return
            }
            defer { sqlite3_finalize(stmt) }
            for seq in seqs {
                sqlite3_reset(stmt)
                sqlite3_bind_int(stmt, 1, value)
                sqlite3_bind_int64(stmt, 2, seq)
                sqlite3_step(stmt)
            }
            sqlite3_exec(db, "COMMIT", nil, nil, nil)
        }
    }

    private func readRow(_ stmt: OpaquePointer) -> StoredFrame {
        let blobPtr = sqlite3_column_blob(stmt, 13)
        let blobLen = sqlite3_column_bytes(stmt, 13)
        let payload = (blobPtr != nil && blobLen > 0) ? Data(bytes: blobPtr!, count: Int(blobLen)) : Data()

        return StoredFrame(
            seq: sqlite3_column_int64(stmt, 0),
            rootId: String(cString: sqlite3_column_text(stmt, 1)),
            receivedAt: sqlite3_column_int64(stmt, 2),
            mediaType: UInt8(sqlite3_column_int(stmt, 3)),
            codec: UInt8(sqlite3_column_int(stmt, 4)),
            sampleRate: sqlite3_column_int(stmt, 5),
            channels: UInt8(sqlite3_column_int(stmt, 6)),
            durationMs: sqlite3_column_int(stmt, 7),
            rootAt: sqlite3_column_int64(stmt, 8),
            liveOrdinal: sqlite3_column_int64(stmt, 9),
            flags: UInt8(sqlite3_column_int(stmt, 10)),
            geoLat: Float(sqlite3_column_double(stmt, 11)),
            geoLng: Float(sqlite3_column_double(stmt, 12)),
            payload: payload,
            uploaded: sqlite3_column_int(stmt, 14)
        )
    }
}
