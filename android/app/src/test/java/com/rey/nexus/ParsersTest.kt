package com.rey.nexus

import com.rey.nexus.importer.*
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ParsersTest {
    @Test fun mojibakeIsRepaired() {
        assertEquals("Café", fixMojibake("CafÃ©"))
        assertEquals("plain", fixMojibake("plain"))
    }

    @Test fun metaMessagesParseWithOwner() {
        val sink = Sink().apply { owners += "Rey" }
        MetaParsers.messages(JSONObject("""{"participants":[{"name":"Ana"},{"name":"Rey"}],"title":"Ana","thread_path":"inbox/ana_1",
            "messages":[{"sender_name":"Ana","timestamp_ms":1700000000000,"content":"Hi"},{"sender_name":"Rey","timestamp_ms":1700000060000,"content":"Hello!"}]}"""),
            "your_instagram_activity/messages/inbox/ana_1/message_1.json", sink)
        assertEquals(2, sink.items.size)
        assertEquals(true, sink.items[1].isSelf)
        assertEquals("Ana", sink.items[0].counterpart)
        assertEquals("instagram", sink.items[0].source)
    }

    @Test fun stableIdsDedupe() {
        val a = Sink(); val b = Sink()
        listOf(a, b).forEach { it.add("x", "like", 1.0, title = "t", identity = listOf("1")) }
        assertEquals(a.items[0].id, b.items[0].id)
    }

    @Test fun whatsAppAndMyActivity() {
        val s = Sink()
        WhatsAppParser.parse("12/03/2024, 21:05 - Ana: hello there\n12/03/2024, 21:06 - Rey: hi!\nsecond line", "Ana", s)
        assertEquals(2, s.items.size)
        assertTrue(s.items[1].body!!.contains("second line"))
        val g = Sink()
        GoogleParsers.myActivity(JSONArray("""[{"header":"YouTube","title":"Watched Cats","time":"2024-01-01T10:00:00Z","subtitles":[{"name":"Pets"}]}]"""), g)
        assertEquals("watch", g.items[0].kind)
        assertEquals("Pets", g.items[0].counterpart)
    }
}
