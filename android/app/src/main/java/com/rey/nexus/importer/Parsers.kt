package com.rey.nexus.importer

import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.time.Instant
import java.util.Locale

/** Meta exports encode UTF-8 as Latin-1 escapes ("CafÃ©"); re-decode when that's what happened. */
fun fixMojibake(s: String): String {
    if (s.none { it.code in 0x80..0xFF }) return s
    if (s.any { it.code > 0xFF }) return s
    return runCatching { String(s.map { it.code.toByte() }.toByteArray(), Charsets.UTF_8) }.getOrDefault(s).let { if (it.contains('�')) s else it }
}

private fun JSONObject.str(k: String): String? = optString(k, "").takeIf { it.isNotEmpty() }?.let(::fixMojibake)

object MetaParsers {
    fun ownerName(root: JSONObject): String? {
        val users = root.optJSONArray("profile_user") ?: return null
        val map = users.optJSONObject(0)?.optJSONObject("string_map_data") ?: return null
        return map.optJSONObject("Name")?.str("value") ?: map.optJSONObject("Username")?.str("value")
    }

    fun messages(root: JSONObject, path: String, sink: Sink) {
        val title = root.str("title") ?: "Chat"
        val participants = (0 until (root.optJSONArray("participants")?.length() ?: 0)).mapNotNull { root.getJSONArray("participants").optJSONObject(it)?.str("name") }
        val thread = "meta:" + (root.str("thread_path") ?: path.substringBeforeLast('/'))
        val source = if (path.lowercase().contains("instagram")) "instagram" else "messenger"
        val msgs = root.optJSONArray("messages") ?: return
        val owner = sink.owners.firstOrNull()
        for (i in 0 until msgs.length()) {
            val m = msgs.optJSONObject(i) ?: continue
            val sender = m.str("sender_name")
            val ts = m.optLong("timestamp_ms", 0).takeIf { it > 0 }?.div(1000.0)
            val body = m.str("content") ?: when {
                m.has("photos") -> "[${m.getJSONArray("photos").length()} photo]"
                m.has("videos") -> "[video]"
                m.has("audio_files") -> "[voice message]"
                else -> null
            }
            val mine = owner?.let { sender == it }
            val counterpart = if (participants.size <= 2) participants.firstOrNull { it != owner } ?: title else title
            sink.add(source, "message", ts, body = body, actor = sender, isSelf = mine, threadId = thread, counterpart = counterpart,
                identity = listOf(thread, ts?.toString(), sender, body))
        }
    }

    /** Generic walker for Meta activity files: string_list_data / string_map_data / label_values. */
    fun activity(root: Any, path: String, sink: Sink) {
        val lower = path.lowercase()
        val source = if (lower.contains("instagram") || lower.contains("your_instagram_activity")) "instagram" else "facebook"
        val kind = when {
            lower.contains("like") -> "like"; lower.contains("comment") -> "comment"; lower.contains("saved") -> "save"
            lower.contains("follow") || lower.contains("friend") -> "follow"; lower.contains("search") -> "search"
            lower.contains("topic") || lower.contains("interest") -> "interest"; lower.contains("post") -> "post"
            else -> "activity"
        }
        fun visit(o: JSONObject) {
            val list = o.optJSONArray("string_list_data")
            val map = o.optJSONObject("string_map_data")
            val title = o.str("title")
            if (list != null) for (i in 0 until list.length()) {
                val e = list.optJSONObject(i) ?: continue
                val ts = e.optLong("timestamp", 0).takeIf { it > 0 }?.toDouble()
                sink.add(source, kind, ts, title = title ?: e.str("value"), body = e.str("value"), isSelf = true, counterpart = title,
                    identity = listOf(path, title, e.str("value"), ts?.toString()))
            }
            if (map != null) {
                val keys = map.keys().asSequence().sorted().toList()
                val values = keys.mapNotNull { k -> map.optJSONObject(k)?.let { it.str("value") ?: it.str("href") } }
                val ts = keys.firstNotNullOfOrNull { k -> map.optJSONObject(k)?.optLong("timestamp", 0)?.takeIf { it > 0 } }?.toDouble()
                if (values.isNotEmpty()) sink.add(source, kind, ts, title = values.first(), body = values.joinToString(" · "), isSelf = true,
                    identity = listOf(path) + values + listOf(ts?.toString()))
            }
            o.keys().forEach { k ->
                when (val v = o.opt(k)) { is JSONArray -> for (i in 0 until v.length()) v.optJSONObject(i)?.let(::visit); is JSONObject -> if (k != "string_map_data") visit(v) }
            }
        }
        when (root) { is JSONObject -> visit(root); is JSONArray -> for (i in 0 until root.length()) root.optJSONObject(i)?.let(::visit) }
    }
}

object GoogleParsers {
    fun isMyActivity(a: JSONArray) = a.optJSONObject(0)?.let { it.has("header") && it.has("time") } == true

    fun myActivity(a: JSONArray, sink: Sink) {
        for (i in 0 until a.length()) {
            val o = a.optJSONObject(i) ?: continue
            val title = o.str("title") ?: continue
            val header = o.str("header") ?: "Google"
            val ts = runCatching { Instant.parse(o.getString("time")).epochSecond.toDouble() }.getOrNull()
            val channel = o.optJSONArray("subtitles")?.optJSONObject(0)?.str("name")
            val (source, kind, text) = when {
                header.contains("YouTube") && title.startsWith("Watched ") -> Triple("youtube", "watch", title.removePrefix("Watched "))
                title.startsWith("Searched for ") -> Triple("google", "search", title.removePrefix("Searched for "))
                title.startsWith("Visited ") -> Triple("google", "view", title.removePrefix("Visited "))
                else -> Triple("google", "activity", title)
            }
            sink.add(source, kind, ts, title = text, isSelf = true, counterpart = channel, category = header, identity = listOf(header, title, ts?.toString()))
        }
    }
}

object WhatsAppParser {
    private val line = Regex("""^\[?(\d{1,2}[/.]\d{1,2}[/.]\d{2,4}),? (\d{1,2}:\d{2}(?::\d{2})?(?:\s?[APap]\.?[Mm]\.?)?)\]?(?: -)? ([^:]+): (.*)$""")
    fun looksLike(text: String) = text.lineSequence().take(20).count { line.matches(it.trim()) } >= 2
    fun chatName(path: String) = path.substringAfterLast('/').removePrefix("WhatsApp Chat with ").removeSuffix(".txt").removePrefix("_chat")
        .ifBlank { "WhatsApp chat" }

    fun parse(text: String, chat: String, sink: Sink) {
        val thread = "whatsapp:$chat"
        val formats = listOf("d/M/yy H:mm", "M/d/yy h:mm a", "d/M/yyyy H:mm", "M/d/yyyy h:mm a", "d.M.yy H:mm", "d/M/yy H:mm:ss", "M/d/yy h:mm:ss a")
            .map { SimpleDateFormat(it, Locale.US).apply { isLenient = false } }
        var last: Triple<Double?, String, StringBuilder>? = null
        fun flush() { last?.let { (ts, who, sb) ->
            sink.add("whatsapp", "message", ts, body = sb.toString(), actor = who, threadId = thread, counterpart = chat,
                isSelf = if (sink.owners.isEmpty()) null else who in sink.owners, identity = listOf(thread, ts?.toString(), who, sb.toString()))
        } }
        for (raw in text.lineSequence()) {
            val m = line.matchEntire(raw.trim().replace(' ', ' '))
            if (m != null) {
                flush()
                val stamp = "${m.groupValues[1]} ${m.groupValues[2].replace(".", "").uppercase()}"
                val ts = formats.firstNotNullOfOrNull { f -> runCatching { f.parse(stamp)?.time?.div(1000.0) }.getOrNull() }
                last = Triple(ts, m.groupValues[3], StringBuilder(m.groupValues[4]))
            } else last?.third?.append('\n')?.append(raw)
        }
        flush()
    }
}
