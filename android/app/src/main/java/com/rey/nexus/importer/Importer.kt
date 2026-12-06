package com.rey.nexus.importer

import android.content.Context
import android.net.Uri
import com.rey.nexus.data.ImportRecord
import com.rey.nexus.data.Item
import com.rey.nexus.data.VaultDb
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

data class ImportResult(val fileName: String, val parsed: Int, val inserted: Int, val updated: Int, val alreadyImported: Boolean, val warnings: List<String>)

/**
 * Imports exports from a local copy: the picked document is first copied into app storage
 * (Storage Access Framework), fingerprinted, then parsed entry by entry without unzipping to disk.
 */
class Importer(private val context: Context) {
    private val dao = VaultDb.get(context).dao()

    suspend fun importUri(uri: Uri, force: Boolean = false, progress: (String, Float) -> Unit = { _, _ -> }): ImportResult {
        val name = displayName(uri)
        val dir = File(context.filesDir, "Imported").apply { mkdirs() }
        val local = uniqueFile(dir, name)
        progress("Copying", 0.02f)
        context.contentResolver.openInputStream(uri)?.use { input -> local.outputStream().use { input.copyTo(it, 1 shl 20) } }
            ?: error("Couldn't open $name")
        return importFile(local, force, progress)
    }

    suspend fun importFile(file: File, force: Boolean = false, progress: (String, Float) -> Unit = { _, _ -> }): ImportResult {
        progress("Checking file", 0.05f)
        val fp = sha256(file)
        dao.importRecord(fp)?.let { if (!force) return ImportResult(file.name, it.itemCount, 0, 0, true, emptyList()) }
        val sink = Sink()
        if (isZip(file)) {
            ZipFile(file).use { zip ->
                val entries = zip.entries().toList().filter { !it.isDirectory && !it.name.contains("__MACOSX") }
                val owner = entries.firstOrNull { it.name.endsWith("personal_information.json") }?.let { e ->
                    runCatching { MetaParsers.ownerName(JSONObject(zip.getInputStream(e).bufferedReader().readText())) }.getOrNull()
                }
                owner?.let { sink.owners += it }
                entries.forEachIndexed { i, e ->
                    if (i % 10 == 0) progress("Reading your data", 0.1f + 0.8f * i / entries.size.coerceAtLeast(1))
                    if (e.size > 200L * 1024 * 1024) { sink.warn("Skipped ${e.name} (too large)"); return@forEachIndexed }
                    runCatching { parseEntry(e.name, zip.getInputStream(e).readBytes(), sink) }.onFailure { sink.warn("Skipped ${e.name}") }
                }
            }
        } else {
            parseEntry(file.name, file.readBytes(), sink)
        }
        progress("Saving to your vault", 0.92f)
        val (ins, upd) = save(sink.items, fp)
        dao.save(ImportRecord(fp, file.name, System.currentTimeMillis(), sink.items.size))
        if (sink.items.isEmpty()) sink.warn("No supported records found. For Instagram/Facebook choose JSON format, not HTML.")
        progress("Done", 1f)
        return ImportResult(file.name, sink.items.size, ins, upd, false, sink.warnings)
    }

    private fun parseEntry(path: String, bytes: ByteArray, sink: Sink) {
        val lower = path.lowercase()
        when {
            lower.endsWith(".json") -> {
                val text = String(bytes, Charsets.UTF_8).trim()
                if (text.isEmpty()) return
                val root: Any = if (text.startsWith("[")) JSONArray(text) else JSONObject(text)
                when {
                    root is JSONObject && root.has("messages") && root.has("participants") -> MetaParsers.messages(root, path, sink)
                    root is JSONArray && GoogleParsers.isMyActivity(root) -> GoogleParsers.myActivity(root, sink)
                    else -> MetaParsers.activity(root, path, sink)
                }
            }
            lower.endsWith(".txt") -> {
                val text = String(bytes, Charsets.UTF_8)
                if (WhatsAppParser.looksLike(text)) WhatsAppParser.parse(text, WhatsAppParser.chatName(path), sink)
            }
        }
    }

    private suspend fun save(items: List<Item>, importId: String): Pair<Int, Int> {
        var inserted = 0; var updated = 0
        items.distinctBy { it.id }.chunked(500).forEach { chunk ->
            val existing = dao.hashes(chunk.map { it.id }).associate { it.id to it.contentHash }
            val changed = chunk.filter { existing[it.id] != it.contentHash }
            inserted += changed.count { it.id !in existing }
            updated += changed.count { it.id in existing }
            if (changed.isNotEmpty()) dao.upsert(changed.map { it.copy(importId = importId) })
        }
        return inserted to updated
    }

    private fun displayName(uri: Uri): String =
        context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: uri.lastPathSegment ?: "import"

    private fun uniqueFile(dir: File, name: String): File {
        var f = File(dir, name); var n = 2
        while (f.exists()) { f = File(dir, "${name.substringBeforeLast('.')} $n.${name.substringAfterLast('.', "")}".trimEnd('.')); n++ }
        return f
    }

    private fun isZip(f: File) = f.inputStream().use { val b = ByteArray(2); it.read(b) == 2 && b[0] == 'P'.code.toByte() && b[1] == 'K'.code.toByte() }

    private fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { input -> val buf = ByteArray(1 shl 20); while (true) { val n = input.read(buf); if (n <= 0) break; md.update(buf, 0, n) } }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}

/** Collects parsed records; stable ids come from [identity] so re-imports update instead of duplicating. */
class Sink {
    val items = mutableListOf<Item>()
    val warnings = mutableListOf<String>()
    val owners = mutableSetOf<String>()
    fun warn(s: String) { if (warnings.size < 20) warnings += s }
    fun add(source: String, kind: String, ts: Double?, title: String? = null, body: String? = null, actor: String? = null, isSelf: Boolean? = null,
            threadId: String? = null, counterpart: String? = null, category: String? = null, identity: List<String?>) {
        val id = hash(listOf(source, kind) + identity.map { it ?: "" })
        val content = hash(listOf(title, body, actor, isSelf?.toString(), counterpart, category, ts?.toString()).map { it ?: "" })
        items += Item(id, source, kind, ts, title, body, actor, isSelf, threadId, counterpart, category, content)
    }
    companion object {
        fun hash(parts: List<String>): String {
            val md = MessageDigest.getInstance("SHA-256")
            parts.forEach { md.update(it.toByteArray()); md.update(0) }
            return md.digest().take(16).joinToString("") { "%02x".format(it) }
        }
    }
}
