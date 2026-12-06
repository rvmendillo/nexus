package com.rey.nexus.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.rey.nexus.data.Item
import java.text.DateFormat
import java.util.Date

private val Night = Color(0xFF05071A)
private val Indigo = Color(0xFF0A0E2E)
private val Cyan = Color(0xFF78E6FF)
private val Violet = Color(0xFFAA8CFF)
private val Card = Color(0x14FFFFFF)

private val NexusColors = darkColorScheme(primary = Cyan, secondary = Violet, background = Night, surface = Indigo, onBackground = Color.White, onSurface = Color.White)

private fun fmt(ts: Double?) = ts?.let { DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date((it * 1000).toLong())) } ?: "—"

@Composable
fun NexusApp(vm: NexusViewModel) {
    var tab by remember { mutableIntStateOf(0) }
    MaterialTheme(colorScheme = NexusColors) {
        Scaffold(
            containerColor = Night,
            bottomBar = {
                NavigationBar(containerColor = Indigo) {
                    listOf("Home" to Icons.Filled.AutoAwesome, "Timeline" to Icons.Filled.Timeline, "People" to Icons.Filled.People, "Connect" to Icons.Filled.Download)
                        .forEachIndexed { i, (label, icon) ->
                            NavigationBarItem(selected = tab == i, onClick = { tab = i }, icon = { Icon(icon, label) }, label = { Text(label) })
                        }
                }
            }
        ) { pad ->
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Night, Indigo, Color(0xFF1A0D38)))).padding(pad)) {
                when (tab) {
                    0 -> HomeScreen(vm) { tab = 3 }
                    1 -> TimelineScreen(vm)
                    2 -> PeopleScreen(vm)
                    else -> ConnectScreen(vm)
                }
            }
        }
    }
}

@Composable
private fun CardBox(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().background(Card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp), content = content)

@Composable
fun HomeScreen(vm: NexusViewModel, openConnect: () -> Unit) {
    val o by vm.overview.collectAsState()
    LazyColumn(Modifier.fillMaxSize().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item { Spacer(Modifier.height(16.dp)); Text("NEXUS", fontSize = 34.sp, fontWeight = FontWeight.Black, color = Cyan) }
        if (o.items == 0) item {
            CardBox {
                Text("Your universe awaits", fontWeight = FontWeight.Bold, fontSize = 20.sp)
                Text("Import your Instagram, Facebook/Messenger, WhatsApp or Google exports. Everything stays on this phone.", color = Color.White.copy(0.7f))
                Button(onClick = openConnect) { Text("Import data") }
            }
        } else {
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Box(Modifier.weight(1f)) { CardBox { Text("%,d".format(o.items), fontSize = 26.sp, fontWeight = FontWeight.Bold); Text("moments captured", color = Color.White.copy(0.6f)) } }
                    Box(Modifier.weight(1f)) { CardBox { Text("${o.people.size}", fontSize = 26.sp, fontWeight = FontWeight.Bold); Text("people", color = Color.White.copy(0.6f)) } }
                }
            }
            o.moment?.let { m -> item {
                CardBox {
                    Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                        Text("Memory Lane", fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                        IconButton(onClick = { vm.shuffleMoment() }) { Icon(Icons.Filled.Shuffle, "Shuffle", tint = Cyan) }
                    }
                    Text("“${m.body}”", fontSize = 17.sp)
                    Text("${m.source} · ${fmt(m.timestamp)}${m.counterpart?.let { " · to $it" } ?: ""}", color = Color.White.copy(0.55f), fontSize = 12.sp)
                }
            } }
            item { CardBox {
                Text("Sources", fontWeight = FontWeight.Bold)
                o.sources.forEach { Text("${it.name} · %,d".format(it.count), color = Color.White.copy(0.75f)) }
            } }
        }
        item { Spacer(Modifier.height(24.dp)) }
    }
}

@Composable
fun TimelineScreen(vm: NexusViewModel) {
    var q by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<Item>>(emptyList()) }
    LaunchedEffect(q) { items = vm.search(q) }
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        OutlinedTextField(q, { q = it }, Modifier.fillMaxWidth(), placeholder = { Text("Search everything") }, leadingIcon = { Icon(Icons.Filled.Search, null) }, singleLine = true)
        Spacer(Modifier.height(10.dp))
        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(items, key = { it.id }) { i ->
                CardBox {
                    Text("${i.source} · ${i.kind} · ${fmt(i.timestamp)}", color = Cyan, fontSize = 12.sp)
                    Text(i.body ?: i.title ?: "", maxLines = 4)
                    i.counterpart?.let { Text(it, color = Color.White.copy(0.55f), fontSize = 12.sp) }
                }
            }
        }
    }
}

@Composable
fun PeopleScreen(vm: NexusViewModel) {
    val o by vm.overview.collectAsState()
    val now = System.currentTimeMillis() / 1000.0
    LazyColumn(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item { Text("People", fontSize = 28.sp, fontWeight = FontWeight.Bold) }
        items(o.people, key = { it.name }) { p ->
            val fading = p.total >= 50 && (p.last ?: now) < now - 120 * 86_400
            CardBox {
                Text(p.name, fontWeight = FontWeight.SemiBold)
                Text("%,d messages · you sent %,d · last %s%s".format(p.total, p.sent, fmt(p.last), if (fading) " · reconnect?" else ""), color = Color.White.copy(0.6f), fontSize = 13.sp)
                LinearProgressIndicator(progress = { p.sent.toFloat() / p.total.coerceAtLeast(1) }, Modifier.fillMaxWidth(), color = Cyan, trackColor = Violet.copy(0.4f))
            }
        }
    }
}

@Composable
fun ConnectScreen(vm: NexusViewModel) {
    val jobs by vm.jobs.collectAsState()
    val o by vm.overview.collectAsState()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris -> if (uris.isNotEmpty()) vm.import(uris) }
    LazyColumn(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { Text("Connect", fontSize = 28.sp, fontWeight = FontWeight.Bold) }
        item { CardBox {
            Text("Import exports & files", fontWeight = FontWeight.Bold)
            Text("ZIP or JSON from Instagram / Facebook / Messenger (JSON format), WhatsApp chat .txt, Google Takeout My Activity. NEXUS copies the file into the app first, then imports from that local copy — the same file is never imported twice.", color = Color.White.copy(0.65f), fontSize = 13.sp)
            Button(onClick = { picker.launch(arrayOf("application/zip", "application/json", "text/plain", "application/octet-stream", "*/*")) }) { Text("Choose files") }
        } }
        items(jobs.reversed()) { j -> CardBox {
            Text(j.name, fontWeight = FontWeight.SemiBold)
            Text(j.phase, color = if (j.error != null) Color(0xFFFF8C73) else Cyan, fontSize = 13.sp)
            if (j.result == null && j.error == null) LinearProgressIndicator(progress = { j.fraction }, Modifier.fillMaxWidth())
            j.result?.let { r -> Text("%,d records · %,d new · %,d updated".format(r.parsed, r.inserted, r.updated), fontSize = 13.sp)
                r.warnings.take(3).forEach { Text("⚠ $it", color = Color(0xFFFFC76B), fontSize = 12.sp) }
                if (r.alreadyImported) Text("Already imported — nothing duplicated.", color = Color.White.copy(0.6f), fontSize = 12.sp) }
            j.error?.let { Text(it, color = Color(0xFFFF8C73), fontSize = 12.sp) }
        } }
        if (o.history.isNotEmpty()) item { CardBox {
            Text("Import history", fontWeight = FontWeight.Bold)
            o.history.take(20).forEach { Text("${it.fileName} · %,d records".format(it.itemCount), color = Color.White.copy(0.7f), fontSize = 13.sp) }
        } }
        item { TextButton(onClick = { vm.eraseAll() }) { Text("Erase all data", color = Color(0xFFFF8C73)) } }
    }
}
