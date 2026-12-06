package com.rey.nexus.data

import android.content.Context
import androidx.room.*

/** One normalized record from any source (mirrors NexusKit `Item`). Stable [id] makes re-imports upserts. */
@Entity(tableName = "item", indices = [Index("timestamp"), Index("kind"), Index("source"), Index("counterpart")])
data class Item(
    @PrimaryKey val id: String,
    val source: String,
    val kind: String,
    val timestamp: Double?,
    val title: String? = null,
    val body: String? = null,
    val actor: String? = null,
    val isSelf: Boolean? = null,
    val threadId: String? = null,
    val counterpart: String? = null,
    val category: String? = null,
    val contentHash: String = "",
    val importId: String? = null,
)

@Fts4(contentEntity = Item::class)
@Entity(tableName = "item_fts")
data class ItemFts(val title: String?, val body: String?, val counterpart: String?)

/** Import ledger: SHA-256 of every imported file, so the same export is never duplicated. */
@Entity(tableName = "import_record")
data class ImportRecord(@PrimaryKey val fingerprint: String, val fileName: String, val importedAt: Long, val itemCount: Int)

data class PersonCount(val name: String, val total: Int, val sent: Int, val last: Double?)
data class NameCount(val name: String, val count: Int)

@Dao
interface VaultDao {
    @Query("SELECT id, contentHash FROM item WHERE id IN (:ids)")
    suspend fun hashes(ids: List<String>): List<IdHash>

    @Upsert suspend fun upsert(items: List<Item>)

    @Query("SELECT COUNT(*) FROM item") suspend fun count(): Int

    @Query("SELECT * FROM import_record WHERE fingerprint = :fp") suspend fun importRecord(fp: String): ImportRecord?
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun save(record: ImportRecord)
    @Query("SELECT * FROM import_record ORDER BY importedAt DESC") suspend fun history(): List<ImportRecord>

    @Query("""SELECT counterpart AS name, COUNT(*) AS total, SUM(CASE WHEN isSelf = 1 THEN 1 ELSE 0 END) AS sent, MAX(timestamp) AS last
              FROM item WHERE kind = 'message' AND counterpart IS NOT NULL GROUP BY counterpart ORDER BY total DESC LIMIT :limit""")
    suspend fun people(limit: Int = 200): List<PersonCount>

    @Query("SELECT source AS name, COUNT(*) AS count FROM item GROUP BY source ORDER BY count DESC") suspend fun sources(): List<NameCount>

    @Query("SELECT * FROM item WHERE timestamp IS NOT NULL ORDER BY timestamp DESC LIMIT :limit OFFSET :offset")
    suspend fun timeline(limit: Int = 100, offset: Int = 0): List<Item>

    @Query("SELECT item.* FROM item JOIN item_fts ON item_fts.rowid = item.rowid WHERE item_fts MATCH :q LIMIT 60")
    suspend fun search(q: String): List<Item>

    @Query("SELECT body FROM item WHERE isSelf = 1 AND body IS NOT NULL AND kind IN ('message','post','comment') ORDER BY timestamp DESC LIMIT :limit")
    suspend fun ownTexts(limit: Int = 20000): List<String>

    @Query("""SELECT * FROM item WHERE rowid >= :start AND isSelf = 1 AND body IS NOT NULL AND length(body) BETWEEN 25 AND 420
              AND kind IN ('message','post','comment','note') ORDER BY rowid LIMIT 1""")
    suspend fun momentFrom(start: Long): Item?
    @Query("SELECT MAX(rowid) FROM item") suspend fun maxRow(): Long?

    @Query("DELETE FROM item") suspend fun eraseItems()
    @Query("DELETE FROM import_record") suspend fun eraseLedger()
}

data class IdHash(val id: String, val contentHash: String)

@Database(entities = [Item::class, ItemFts::class, ImportRecord::class], version = 1, exportSchema = false)
abstract class VaultDb : RoomDatabase() {
    abstract fun dao(): VaultDao
    companion object {
        @Volatile private var instance: VaultDb? = null
        fun get(context: Context): VaultDb = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext, VaultDb::class.java, "nexus-vault.db").build().also { instance = it }
        }
    }
}
