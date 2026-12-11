// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.session

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.crispvane.tockslip.core.TockslipNativeBridge
import org.crispvane.tockslip.storage.DeleteOutcome
import org.crispvane.tockslip.storage.SaveOutcome
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.SlipStore
import org.crispvane.tockslip.storage.SnapshotEntry
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.insertPlainTextAtSelection

/** Narrow shared-core seam so JVM session tests can run with or without a loaded JNI library. */
interface SlipCore {
    fun formatFilename(components: SlipTimestampComponents, rawLine1: String): String
    fun sanitizeSlug(raw: String): String
    fun matchesQuery(query: String, slip: SlipRecord): Boolean
}

object NativeSlipCore : SlipCore {
    override fun formatFilename(components: SlipTimestampComponents, rawLine1: String): String {
        return TockslipNativeBridge.nativeFormatFilename(
            year = components.year,
            month = components.month,
            day = components.day,
            hour24 = components.hour24,
            minute = components.minute,
            second = components.second,
            sequenceNum = components.sequence,
            rawLine1 = rawLine1,
        )
    }

    override fun sanitizeSlug(raw: String): String = TockslipNativeBridge.nativeSanitizeSlug(raw)

    override fun matchesQuery(query: String, slip: SlipRecord): Boolean {
        return TockslipNativeBridge.nativeMatchesQuery(
            query = query,
            relativeFilename = slip.relativeFilename,
            dateYmdInt = slip.dateYmdInt,
            bodyUtf8 = slip.content,
        )
    }
}

/**
 * Lifecycle-resilient editor session controller (`v0.2.0`):
 * - Every editing buffer gets its own [EditTarget] identity so a slow Google Drive write completing
 *   after `+` or slip switch can never rebind or overwrite another note's file.
 * - Flushes outgoing text on `+`, slip switch, snapshot restore, vault switch, and `ON_STOP`.
 * - Honors Tockslip's external-delete non-resurrection policy (`RelocatedAfterExternalDelete` /
 *   `ExternallyDeleted`).
 * - Preserves timestamp & sequence prefixes during manual rename.
 */
class SlipEditorSession(
    private val store: SlipStore,
    private val scope: CoroutineScope,
    private val core: SlipCore = NativeSlipCore,
    private val searchDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val nowMillis: () -> Long = System::currentTimeMillis,
    private var pendingRestoreSlipId: String? = null,
    private val onActiveSlipIdChanged: (String?) -> Unit = {},
) {
    private class EditTarget(var slip: SlipRecord?) {
        var autoSlugPending: Boolean = false
    }

    var slips by mutableStateOf<List<SlipRecord>>(emptyList())
        private set
    var activeSlip by mutableStateOf<SlipRecord?>(null)
        private set
    var editorValue by mutableStateOf(TextFieldValue("", TextRange.Zero))
        private set
    var banner by mutableStateOf<String?>(null)
        private set
    var safActive by mutableStateOf(store.isSafVaultSelected())
        private set
    var searchQuery by mutableStateOf("")
        private set
    var snapshots by mutableStateOf<List<SnapshotEntry>>(emptyList())
        private set
    var focusTrigger by mutableIntStateOf(0)
        private set
    private var matchedSlips by mutableStateOf<List<SlipRecord>>(emptyList())

    val searchResults: List<SlipRecord>
        get() = if (searchQuery.isBlank()) slips else matchedSlips

    val isReadOnly: Boolean
        get() = activeSlip?.isNonUTF8Legacy == true

    private var target = EditTarget(null)
    private val saveMutex = Mutex()
    private val sessionRecords = HashMap<String, SlipRecord>()
    private val renamedIds = HashMap<String, String>()
    private val deletedIds = HashSet<String>()
    private var debounceJob: Job? = null
    private var autoSlugJob: Job? = null
    private var searchJob: Job? = null
    private var rollingJob: Job? = null

    fun start() {
        refresh()
        focusTrigger += 1
        if (rollingJob == null) {
            rollingJob = scope.launch {
                while (isActive) {
                    delay(ROLLING_SNAPSHOT_INTERVAL_MS)
                    val text = editorValue.text
                    if (text.isNotEmpty()) {
                        store.writeRollingSnapshot(activeSlip?.relativeFilename ?: "draft.md", text)
                    }
                }
            }
        }
    }

    fun onEditorValueChange(incoming: TextFieldValue) {
        val textChanged = incoming.text != editorValue.text
        if (textChanged && isReadOnly) return
        editorValue = incoming
        if (!textChanged) return
        scheduleDebouncedSave()
        if (target.autoSlugPending) scheduleAutoSlug(target)
    }

    fun pastePlainText(plain: String) {
        if (isReadOnly || plain.isEmpty()) return
        onEditorValueChange(insertPlainTextAtSelection(editorValue, plain))
    }

    fun startNewBlankSlip() {
        switchTo(newSlip = null, text = "")
        focusTrigger += 1
    }

    fun openSlip(selected: SlipRecord): Job = scope.launch {
        saveMutex.withLock { }
        val currentId = resolveRenamedId(selected.id)
        val current = sessionRecords[currentId] ?: slips.firstOrNull { it.id == currentId } ?: selected
        if (current.id == target.slip?.id) return@launch
        switchTo(newSlip = current, text = current.content)
        banner = if (current.isNonUTF8Legacy) READ_ONLY_LEGACY_BANNER else null
    }

    private fun resolveRenamedId(id: String): String {
        var resolved = id
        var hops = 0
        while (hops < MAX_RENAME_HOPS) {
            resolved = renamedIds[resolved] ?: break
            hops += 1
        }
        return resolved
    }

    fun loadSnapshots() {
        scope.launch { snapshots = store.listSnapshots() }
    }

    fun restoreSnapshot(entry: SnapshotEntry) {
        scope.launch {
            val restored = store.readSnapshot(entry) ?: run {
                banner = "Could not read recovery snapshot ${entry.filename}."
                return@launch
            }
            switchTo(newSlip = null, text = restored)
            scheduleDebouncedSave()
        }
    }

    fun onSearchQueryChange(query: String) {
        searchQuery = query
        rerunSearch(debounce = true)
    }

    fun dismissBanner() {
        banner = null
    }

    fun flush(): Job {
        debounceJob?.cancel()
        val t = target
        return scope.launch { persist(t, bodyOverride = null) }
    }

    fun close(): Job {
        val flushJob = flush()
        rollingJob?.cancel()
        autoSlugJob?.cancel()
        searchJob?.cancel()
        return flushJob
    }

    fun refresh(): Job = scope.launch {
        try {
            val listing = store.listSlips()
            safActive = store.isSafVaultSelected()
            if (listing.safAccessLost) {
                handleSafAccessLost()
            } else if (listing.listingFailed) {
                banner = "Could not read selected folder. Showing last known list."
            } else if (listing.skippedOversizedCount > 0 && banner == null) {
                banner = "${listing.skippedOversizedCount} file(s) larger than 4 MiB were skipped."
            }
            publishSlips(mergeWithSessionRecords(listing.slips))
            restorePendingSlip()
            if (!listing.safAccessLost && !listing.listingFailed) {
                dropCleanExternallyDeletedIfMissing(listing.slips)
            }
            adoptExternalEditIfClean()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            banner = "Could not refresh notes: ${e.message ?: e.javaClass.simpleName}"
        }
    }

    fun switchVault(applySelection: () -> Unit): Job {
        debounceJob?.cancel()
        autoSlugJob?.cancel()
        val old = target
        val oldBody = editorValue.text
        return scope.launch {
            if (needsPersist(old.slip, oldBody)) {
                persist(old, bodyOverride = oldBody)
            }
            saveMutex.withLock {
                applySelection()
                sessionRecords.clear()
                renamedIds.clear()
                deletedIds.clear()
                if (old === target) {
                    target = EditTarget(null)
                    activeSlip = null
                    onActiveSlipIdChanged(null)
                    editorValue = TextFieldValue("", TextRange.Zero)
                    banner = null
                }
            }
            refresh().join()
        }
    }

    fun renameDraftForActiveSlip(): String {
        val base = activeSlip?.relativeFilename?.substringAfterLast("/")?.removeSuffix(".md") ?: return ""
        return if (parseTimestampAndSeqComponents("$base.md") != null) {
            base.split("_").drop(TIMESTAMP_PART_COUNT).joinToString("_")
        } else {
            base
        }
    }

    fun renameActiveSlip(draft: String): Job {
        val t = target
        return scope.launch {
            saveMutex.withLock {
                val current = t.slip ?: return@withLock
                val base = current.relativeFilename.substringAfterLast("/")
                val newName = try {
                    val parsed = parseTimestampAndSeqComponents(base)
                    if (parsed != null) {
                        core.formatFilename(parsed, draft)
                    } else {
                        core.sanitizeSlug(draft).takeIf { it.isNotBlank() }?.let { "$it.md" }.orEmpty()
                    }
                } catch (_: Exception) {
                    ""
                }
                if (newName.isBlank()) {
                    banner = "RENAME FAILED: name contains no filename-safe characters."
                    return@withLock
                }
                if (newName == base) return@withLock
                val renamed = store.renameSlip(current, newName)
                if (renamed == null) {
                    banner = "RENAME FAILED: target name may already exist."
                    return@withLock
                }
                t.autoSlugPending = false
                bindSaved(t, renamed, previousId = current.id)
            }
        }
    }

    fun deleteActiveSlip(): Job {
        debounceJob?.cancel()
        autoSlugJob?.cancel()
        val t = target
        val latestBody = editorValue.text
        return scope.launch {
            saveMutex.withLock {
                val current = t.slip ?: return@withLock
                when (val res = store.deleteSlipSafely(current, latestBody)) {
                    is DeleteOutcome.Deleted -> {
                        sessionRecords.remove(current.id)
                        deletedIds.add(current.id)
                        publishSlips(slips.filterNot { it.id == current.id })
                        t.slip = null
                        if (t === target) {
                            target = EditTarget(null)
                            activeSlip = null
                            onActiveSlipIdChanged(null)
                            editorValue = TextFieldValue("", TextRange.Zero)
                            banner = null
                            focusTrigger += 1
                        }
                    }
                    is DeleteOutcome.Failed -> banner = "DELETE FAILED: ${res.reason}"
                }
            }
        }
    }

    private fun switchTo(newSlip: SlipRecord?, text: String) {
        debounceJob?.cancel()
        autoSlugJob?.cancel()
        val old = target
        val oldBody = editorValue.text
        target = EditTarget(newSlip)
        activeSlip = newSlip
        onActiveSlipIdChanged(newSlip?.id)
        editorValue = TextFieldValue(text, TextRange(text.length))
        banner = null
        if (needsPersist(old.slip, oldBody) || old.autoSlugPending) {
            scope.launch {
                if (needsPersist(old.slip, oldBody)) {
                    persist(old, bodyOverride = oldBody)
                }
                if (old.autoSlugPending) {
                    applyAutoSlug(old, oldBody)
                }
            }
        }
    }

    private fun needsPersist(slip: SlipRecord?, body: String): Boolean {
        if (slip == null) return body.isNotEmpty()
        if (slip.isNonUTF8Legacy) return false
        return slip.content != body
    }

    private fun scheduleDebouncedSave() {
        debounceJob?.cancel()
        val t = target
        debounceJob = scope.launch {
            delay(if (safActive) SAF_DEBOUNCE_MS else PRIVATE_DEBOUNCE_MS)
            scope.launch { persist(t, bodyOverride = null) }
        }
    }

    private suspend fun persist(t: EditTarget, bodyOverride: String?) {
        try {
            saveMutex.withLock {
                val body = bodyOverride ?: run {
                    if (t !== target) return@withLock
                    editorValue.text
                }
                val current = t.slip
                if (!needsPersist(current, body)) return@withLock
                val outcome = store.createOrSaveSlip(
                    existing = current,
                    newBodyUtf8 = body,
                    existingFilenames = slips.map { it.relativeFilename },
                )
                when (outcome) {
                    is SaveOutcome.Saved -> {
                        if (current == null) t.autoSlugPending = true
                        bindSaved(t, outcome.slip, previousId = current?.id)
                        if (t === target) {
                            if (banner?.startsWith(NOT_SAVED_PREFIX) == true) banner = null
                            if (t.autoSlugPending) scheduleAutoSlug(t)
                        }
                    }
                    is SaveOutcome.ConflictForked -> {
                        t.autoSlugPending = false
                        bindSaved(t, outcome.forkedSlip, previousId = null)
                        banner = "External sync change detected. Saved conflict fork: ${outcome.forkedSlip.relativeFilename}"
                    }
                    is SaveOutcome.RelocatedAfterExternalDelete -> {
                        t.autoSlugPending = false
                        bindSaved(t, outcome.slip, previousId = current?.id)
                        banner = "Original file was removed externally. Edits were saved as a new slip: ${outcome.slip.relativeFilename}"
                    }
                    is SaveOutcome.ExternallyDeleted -> {
                        t.autoSlugPending = false
                        if (current != null) {
                            sessionRecords.remove(current.id)
                            deletedIds.add(current.id)
                            publishSlips(slips.filterNot { it.id == current.id })
                        }
                        t.slip = null
                        if (t === target) {
                            target = EditTarget(null)
                            activeSlip = null
                            onActiveSlipIdChanged(null)
                            editorValue = TextFieldValue("", TextRange.Zero)
                            banner = "Open slip was deleted externally and was not recreated."
                        }
                    }
                    is SaveOutcome.FailedNotSaved -> {
                        if (!outcome.benign) {
                            banner = if (outcome.emergencyBackupPath.isNotEmpty()) {
                                "$NOT_SAVED_PREFIX ${outcome.reason} (Emergency backup: ${outcome.emergencyBackupPath})"
                            } else {
                                "$NOT_SAVED_PREFIX ${outcome.reason}"
                            }
                        }
                    }
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            banner = "$NOT_SAVED_PREFIX ${e.message ?: e.javaClass.simpleName}"
        }
    }

    private fun bindSaved(t: EditTarget, saved: SlipRecord, previousId: String?) {
        t.slip = saved
        if (previousId != null && previousId != saved.id) {
            sessionRecords.remove(previousId)
            renamedIds[previousId] = saved.id
        }
        renamedIds.remove(saved.id)
        deletedIds.remove(saved.id)
        sessionRecords[saved.id] = saved
        publishSlips(listOf(saved) + slips.filterNot { it.id == saved.id || it.id == previousId })
        if (t === target) {
            activeSlip = saved
            onActiveSlipIdChanged(saved.id)
        }
    }

    private fun scheduleAutoSlug(t: EditTarget) {
        autoSlugJob?.cancel()
        autoSlugJob = scope.launch {
            delay(AUTO_SLUG_DELAY_MS)
            scope.launch { applyAutoSlug(t, bodyOverride = null) }
        }
    }

    private suspend fun applyAutoSlug(t: EditTarget, bodyOverride: String?) {
        try {
            saveMutex.withLock {
                if (!t.autoSlugPending) return@withLock
                val current = t.slip ?: return@withLock
                val body = bodyOverride ?: if (t === target) editorValue.text else current.content
                val line1 = body.lineSequence().firstOrNull().orEmpty()
                if (line1.isBlank()) return@withLock
                t.autoSlugPending = false
                val base = current.relativeFilename.substringAfterLast("/")
                val parsed = parseTimestampAndSeqComponents(base) ?: return@withLock
                val refined = core.formatFilename(parsed, line1)
                if (refined.isBlank() || refined == base) return@withLock
                val renamed = store.renameSlip(current, refined) ?: return@withLock
                bindSaved(t, renamed, previousId = current.id)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Cosmetic auto-slug failure leaves the slip safely persisted under its sequence name.
        }
    }

    private fun handleSafAccessLost() {
        banner = "Folder access was lost. Saving to Private Vault — use Select SAF Vault Folder to reconnect."
        sessionRecords.clear()
        val t = target
        if (t.slip?.safUriString != null) {
            val body = editorValue.text
            target = EditTarget(null)
            activeSlip = null
            onActiveSlipIdChanged(null)
            if (body.isNotEmpty()) scheduleDebouncedSave()
        }
    }

    private fun mergeWithSessionRecords(listed: List<SlipRecord>): List<SlipRecord> {
        if (sessionRecords.isEmpty() && renamedIds.isEmpty() && deletedIds.isEmpty()) return listed
        val now = nowMillis()
        val listedIds = HashSet<String>(listed.size)
        val merged = ArrayList<SlipRecord>(listed.size + 1)
        for (item in listed) {
            if (item.id in deletedIds || item.id in renamedIds) continue
            listedIds.add(item.id)
            val mine = sessionRecords[item.id]
            val keepMine = mine != null && (
                item.diskSha256 == mine.diskSha256 ||
                    VaultRepository.isStaleSafOwnRead(item.diskSha256, item.content.length, mine, now)
                )
            if (mine != null && keepMine) {
                merged.add(mine.copy(relativeFilename = item.relativeFilename))
            } else {
                if (mine != null && target.slip?.id != item.id) sessionRecords.remove(item.id)
                merged.add(item)
            }
        }
        val settling = sessionRecords.values.filter {
            it.id !in listedIds &&
                it.safUriString != null &&
                (now - it.lastLocalWriteMillis) < VaultRepository.SAF_EMPTY_SETTLE_WINDOW_MS
        }
        return settling + merged
    }

    private fun restorePendingSlip() {
        val wanted = pendingRestoreSlipId ?: return
        pendingRestoreSlipId = null
        if (target.slip != null || editorValue.text.isNotEmpty()) return
        val found = slips.firstOrNull { it.id == wanted } ?: return
        openSlip(found)
    }

    private suspend fun dropCleanExternallyDeletedIfMissing(listed: List<SlipRecord>) {
        val t = target
        val current = t.slip ?: return
        if (editorValue.text != current.content) return
        if (listed.any { it.id == current.id }) return
        saveMutex.withLock {
            if (t !== target || t.slip !== current || editorValue.text != current.content) return@withLock
            val inSafSettle = current.safUriString != null &&
                (nowMillis() - current.lastLocalWriteMillis) < VaultRepository.SAF_EMPTY_SETTLE_WINDOW_MS
            if (inSafSettle) return@withLock
            sessionRecords.remove(current.id)
            deletedIds.add(current.id)
            publishSlips(slips.filterNot { it.id == current.id })
            t.slip = null
            target = EditTarget(null)
            activeSlip = null
            onActiveSlipIdChanged(null)
            editorValue = TextFieldValue("", TextRange.Zero)
            banner = "Open slip was deleted externally and was not recreated."
        }
    }

    private suspend fun adoptExternalEditIfClean() {
        val t = target
        val current = t.slip ?: return
        if (editorValue.text != current.content) return
        val updated = store.reloadSlipIfExternallyChanged(current) ?: return
        saveMutex.withLock {
            if (t !== target || t.slip !== current || editorValue.text != current.content) return@withLock
            bindSaved(t, updated, previousId = null)
            editorValue = TextFieldValue(updated.content, TextRange(updated.content.length))
            if (updated.isNonUTF8Legacy) banner = READ_ONLY_LEGACY_BANNER
        }
    }

    private fun publishSlips(updated: List<SlipRecord>) {
        slips = updated
        if (searchQuery.isNotBlank()) rerunSearch(debounce = false)
    }

    private fun rerunSearch(debounce: Boolean) {
        searchJob?.cancel()
        val query = searchQuery
        if (query.isBlank()) {
            matchedSlips = emptyList()
            return
        }
        searchJob = scope.launch {
            if (debounce) delay(SEARCH_DEBOUNCE_MS)
            val corpus = slips
            val matches = withContext(searchDispatcher) {
                corpus.filter { slip ->
                    ensureActive()
                    try {
                        core.matchesQuery(query, slip)
                    } catch (_: Exception) {
                        false
                    }
                }
            }
            if (query == searchQuery) matchedSlips = matches
        }
    }

    companion object {
        internal const val PRIVATE_DEBOUNCE_MS = 600L
        internal const val SAF_DEBOUNCE_MS = 1200L
        internal const val AUTO_SLUG_DELAY_MS = 1500L
        internal const val SEARCH_DEBOUNCE_MS = 120L
        internal const val ROLLING_SNAPSHOT_INTERVAL_MS = 5 * 60 * 1000L
        private const val TIMESTAMP_PART_COUNT = 8
        private const val MAX_RENAME_HOPS = 16
        internal const val NOT_SAVED_PREFIX = "NOT SAVED:"
        internal const val READ_ONLY_LEGACY_BANNER =
            "READ-ONLY LEGACY FILE: Non-UTF-8 encoding detected; in-place overwrite disabled."
    }
}

data class SlipTimestampComponents(
    val year: Int,
    val month: Int,
    val day: Int,
    val hour24: Int,
    val minute: Int,
    val second: Int,
    val sequence: Long,
)

fun parseTimestampAndSeqComponents(baseFilename: String): SlipTimestampComponents? {
    val stem = baseFilename.removeSuffix(".md")
    val parts = stem.split("_")
    if (parts.size < 8) return null
    val year = parts[0].toIntOrNull() ?: return null
    val day = parts[1].toIntOrNull() ?: return null
    val month = when (parts[2].lowercase()) {
        "jan" -> 1
        "feb" -> 2
        "mar" -> 3
        "apr" -> 4
        "may" -> 5
        "jun" -> 6
        "jul" -> 7
        "aug" -> 8
        "sep" -> 9
        "oct" -> 10
        "nov" -> 11
        "dec" -> 12
        else -> return null
    }
    val hour12 = parts[3].toIntOrNull() ?: return null
    val minute = parts[4].toIntOrNull() ?: return null
    val second = parts[5].toIntOrNull() ?: return null
    val ampm = parts[6].uppercase()
    val hour24 = when {
        ampm == "AM" && hour12 == 12 -> 0
        ampm == "AM" && hour12 in 1..11 -> hour12
        ampm == "PM" && hour12 == 12 -> 12
        ampm == "PM" && hour12 in 1..11 -> hour12 + 12
        else -> return null
    }
    val seq = parts[7].toLongOrNull() ?: return null
    if (day !in 1..31 || minute !in 0..59 || second !in 0..59 || seq <= 0L) return null
    return SlipTimestampComponents(year, month, day, hour24, minute, second, seq)
}
