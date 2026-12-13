package com.anandfactory.anfsdk

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

data class StoredFrame(
    val seq: Long,
    val rootId: String,
    val receivedAt: Long,
    val mediaType: Byte,
    val codec: Byte,
    val sampleRate: Int,
    val channels: Byte,
    val durationMs: Int,
    val rootAt: Long,
    val liveOrdinal: Long,
    val flags: Byte,
    val geoLat: Float,
    val geoLng: Float,
    val payload: ByteArray,
    val uploaded: Int
)

class FrameStore(context: Context) : SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION) {

    companion object {
        private const val DB_NAME = "anf_relay.db"
        private const val DB_VERSION = 1
        private const val TABLE = "frames"
    }

    override fun onConfigure(db: SQLiteDatabase) {
        db.enableWriteAheadLogging()
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("""
            CREATE TABLE $TABLE (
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
            )
        """)
        db.execSQL("CREATE INDEX idx_frames_upload ON $TABLE(uploaded, seq)")
        db.execSQL("CREATE INDEX idx_frames_root ON $TABLE(root_id, seq)")
    }

    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) {}

    fun insertFrame(
        rootId: String,
        deviceSeq: Long,
        mediaType: Byte,
        codec: Byte,
        sampleRate: Int,
        channels: Byte,
        durationMs: Int,
        rootAt: Long,
        liveOrdinal: Long,
        flags: Byte,
        geoLat: Float,
        geoLng: Float,
        payload: ByteArray
    ): Long {
        val cv = ContentValues().apply {
            put("seq", deviceSeq)
            put("root_id", rootId)
            put("received_at", System.currentTimeMillis())
            put("media_type", mediaType.toInt())
            put("codec", codec.toInt())
            put("sample_rate", sampleRate)
            put("channels", channels.toInt())
            put("duration_ms", durationMs)
            put("root_at", rootAt)
            put("live_ordinal", liveOrdinal)
            put("flags", flags.toInt())
            put("geo_lat", geoLat.toDouble())
            put("geo_lng", geoLng.toDouble())
            put("payload", payload)
            put("uploaded", 0)
        }
        return writableDatabase.insertWithOnConflict(TABLE, null, cv, SQLiteDatabase.CONFLICT_IGNORE)
    }

    fun pendingFrames(limit: Int = 50): List<StoredFrame> {
        val frames = mutableListOf<StoredFrame>()
        readableDatabase.rawQuery(
            "SELECT * FROM $TABLE WHERE uploaded = 0 ORDER BY seq ASC LIMIT ?",
            arrayOf(limit.toString())
        ).use { c ->
            while (c.moveToNext()) {
                frames.add(StoredFrame(
                    seq = c.getLong(c.getColumnIndexOrThrow("seq")),
                    rootId = c.getString(c.getColumnIndexOrThrow("root_id")),
                    receivedAt = c.getLong(c.getColumnIndexOrThrow("received_at")),
                    mediaType = c.getInt(c.getColumnIndexOrThrow("media_type")).toByte(),
                    codec = c.getInt(c.getColumnIndexOrThrow("codec")).toByte(),
                    sampleRate = c.getInt(c.getColumnIndexOrThrow("sample_rate")),
                    channels = c.getInt(c.getColumnIndexOrThrow("channels")).toByte(),
                    durationMs = c.getInt(c.getColumnIndexOrThrow("duration_ms")),
                    rootAt = c.getLong(c.getColumnIndexOrThrow("root_at")),
                    liveOrdinal = c.getLong(c.getColumnIndexOrThrow("live_ordinal")),
                    flags = c.getInt(c.getColumnIndexOrThrow("flags")).toByte(),
                    geoLat = c.getFloat(c.getColumnIndexOrThrow("geo_lat")),
                    geoLng = c.getFloat(c.getColumnIndexOrThrow("geo_lng")),
                    payload = c.getBlob(c.getColumnIndexOrThrow("payload")),
                    uploaded = c.getInt(c.getColumnIndexOrThrow("uploaded"))
                ))
            }
        }
        return frames
    }

    fun markSent(seqs: List<Long>) {
        if (seqs.isEmpty()) return
        val db = writableDatabase
        db.beginTransaction()
        try {
            val stmt = db.compileStatement("UPDATE $TABLE SET uploaded = 1 WHERE seq = ?")
            for (seq in seqs) {
                stmt.bindLong(1, seq)
                stmt.executeUpdateDelete()
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun markAcked(seqs: List<Long>) {
        if (seqs.isEmpty()) return
        val db = writableDatabase
        db.beginTransaction()
        try {
            val stmt = db.compileStatement("UPDATE $TABLE SET uploaded = 2 WHERE seq = ?")
            for (seq in seqs) {
                stmt.bindLong(1, seq)
                stmt.executeUpdateDelete()
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun highWatermark(rootId: String): Long {
        readableDatabase.rawQuery(
            "SELECT MAX(seq) FROM $TABLE WHERE root_id = ?",
            arrayOf(rootId)
        ).use { c ->
            if (c.moveToFirst()) return c.getLong(0)
        }
        return 0
    }

    fun pendingCount(): Int {
        readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM $TABLE WHERE uploaded = 0", null
        ).use { c ->
            if (c.moveToFirst()) return c.getInt(0)
        }
        return 0
    }

    fun totalCount(): Int {
        readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM $TABLE", null
        ).use { c ->
            if (c.moveToFirst()) return c.getInt(0)
        }
        return 0
    }

    fun purgeAcked(olderThanMs: Long = 7L * 86400 * 1000) {
        val cutoff = System.currentTimeMillis() - olderThanMs
        writableDatabase.delete(TABLE, "uploaded = 2 AND received_at < ?", arrayOf(cutoff.toString()))
    }

    fun purgeStale(maxAgeMs: Long = 3600_000L) {
        val cutoff = System.currentTimeMillis() - maxAgeMs
        writableDatabase.delete(TABLE, "uploaded < 2 AND (received_at < ? OR root_at < ?)",
            arrayOf(cutoff.toString(), cutoff.toString()))
    }
}
