package com.rey.nexus.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.rey.nexus.data.*
import com.rey.nexus.importer.ImportResult
import com.rey.nexus.importer.Importer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class ImportJob(val name: String, val phase: String = "Waiting", val fraction: Float = 0f, val result: ImportResult? = null, val error: String? = null)

data class Overview(val items: Int = 0, val people: List<PersonCount> = emptyList(), val sources: List<NameCount> = emptyList(),
                    val moment: Item? = null, val history: List<ImportRecord> = emptyList())

class NexusViewModel(app: Application) : AndroidViewModel(app) {
    private val dao = VaultDb.get(app).dao()
    private val importer = Importer(app)
    private val _overview = MutableStateFlow(Overview())
    val overview = _overview.asStateFlow()
    private val _jobs = MutableStateFlow<List<ImportJob>>(emptyList())
    val jobs = _jobs.asStateFlow()
    private val _ready = MutableStateFlow(false)
    val ready = _ready.asStateFlow()

    init { refresh() }

    fun refresh() = viewModelScope.launch {
        _overview.value = withContext(Dispatchers.IO) {
            Overview(dao.count(), dao.people(), dao.sources(), randomMoment(), dao.history())
        }
        _ready.value = true
    }

    fun shuffleMoment() = viewModelScope.launch { _overview.value = _overview.value.copy(moment = withContext(Dispatchers.IO) { randomMoment() }) }

    private suspend fun randomMoment(): Item? {
        val max = dao.maxRow() ?: return null
        return dao.momentFrom((0..max).random()) ?: dao.momentFrom(0)
    }

    suspend fun search(q: String): List<Item> = withContext(Dispatchers.IO) {
        val terms = q.split(Regex("\\s+")).filter { it.isNotBlank() }.joinToString(" OR ") { "\"${it.replace("\"", "")}\"*" }
        if (terms.isEmpty()) dao.timeline() else runCatching { dao.search(terms) }.getOrDefault(emptyList())
    }

    fun import(uris: List<Uri>, force: Boolean = false) = viewModelScope.launch {
        for (uri in uris) {
            val index = _jobs.value.size
            _jobs.value = _jobs.value + ImportJob(uri.lastPathSegment ?: "file")
            fun update(f: (ImportJob) -> ImportJob) { _jobs.value = _jobs.value.toMutableList().also { it[index] = f(it[index]) } }
            try {
                val r = withContext(Dispatchers.IO) { importer.importUri(uri, force) { phase, p -> update { it.copy(phase = phase, fraction = p) } } }
                update { it.copy(name = r.fileName, phase = if (r.alreadyImported) "Already imported" else "Done", fraction = 1f, result = r) }
            } catch (e: Exception) {
                update { it.copy(phase = "Failed", error = e.localizedMessage ?: "Import failed") }
            }
        }
        refresh()
    }

    fun eraseAll() = viewModelScope.launch { withContext(Dispatchers.IO) { dao.eraseItems(); dao.eraseLedger() }; refresh() }
}
