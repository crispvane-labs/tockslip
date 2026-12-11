// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.storage

import android.content.Context
import android.os.FileObserver
import androidx.core.content.edit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.crispvane.tockslip.core.TockslipNativeBridge
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

data class SlipRecord(
    val id: String,
    val relativeFilename: String,
    val content: String,
    val diskSha256: String,
    val dateYmdInt: Int,
    val isNonUTF8Legacy: Boolean = false,
    val safUriString: String? = null,
    val localFile: File? = null,
    val knownOwnWriteHashes: Set<String> = setOf(diskSha256),
    val lastLocalWriteMillis: Long = 0L,
)

data class SnapshotEntry(
    val filename: String,
    val lastModifiedMillis: Long,
    val sizeBytes: Long,
)

sealed interface SaveOutcome {
    data class Saved(val slip: SlipRecord) : SaveOutcome
    data class ConflictForked(val forkedSlip: SlipRecord, val originalFilename: String) : SaveOutcome
    data class RelocatedAfterExternalDelete(val slip: SlipRecord, val originalFilename: String) : SaveOutcome
    data class ExternallyDeleted(val originalFilename: String) : SaveOutcome
    data class FailedNotSaved(
        val reason: String,
        val emergencyBackupPath: String,
        val benign: Boolean = false,
    ) : SaveOutcome
}

sealed interface DeleteOutcome {
    data class Deleted(val backupSnapshotName: String) : DeleteOutcome
    data class Failed(val reason: String) : DeleteOutcome
}

data class VaultListing(
    val slips: List<SlipRecord>,
    val safAccessLost: Boolean = false,
    val listingFailed: Boolean = false,
    val skippedOversizedCount: Int = 0,
)

sealed interface ActiveSlipPollResult {
    data object Unchanged : ActiveSlipPollResult
    data class Updated(val slip: SlipRecord) : ActiveSlipPollResult
    data object Deleted : ActiveSlipPollResult
}

internal enum class PreWriteAction {
    OverwriteInPlace,
    NoOpCleanUnchanged,
    ForkConflict,
    PreserveDirtyBufferAsNewFile,
    DropCleanExternallyDeleted,
}

interface VaultClock {
    fun nowMillis(): Long
    fun nowLocal(): LocalDateTime
}

object SystemVaultClock : VaultClock {
    override fun nowMillis(): Long = System.currentTimeMillis()
    override fun nowLocal(): LocalDateTime = LocalDateTime.now()
}

/** Storage contract consumed by [org.crispvane.tockslip.session.SlipEditorSession]. */
interface SlipStore {
    fun isSafVaultSelected(): Boolean

    fun isProviderSyncing(): Boolean = false

    fun observeExternalChanges(activeSlip: SlipRecord?, onChanged: () -> Unit): Closeable = Closeable {}

    suspend fun listSlips(): VaultListing

    suspend fun listSlips(
        forceProviderRefresh: Boolean,
        activeRelativeFilename: String? = null,
    ): VaultListing = listSlips()

    suspend fun reloadSlipIfExternallyChanged(slip: SlipRecord): SlipRecord?

    suspend fun pollActiveSlipExternalChange(
        slip: SlipRecord,
        forceProviderRefresh: Boolean = false,
    ): ActiveSlipPollResult = reloadSlipIfExternallyChanged(slip)?.let { ActiveSlipPollResult.Updated(it) }
        ?: ActiveSlipPollResult.Unchanged

    suspend fun createOrSaveSlip(
        existing: SlipRecord?,
        newBodyUtf8: String,
        existingFilenames: List<String>,
    ): SaveOutcome

    suspend fun renameSlip(slip: SlipRecord, newBaseFilename: String): SlipRecord?

    suspend fun deleteSlipSafely(slip: SlipRecord, latestBody: String): DeleteOutcome

    suspend fun writeRollingSnapshot(filename: String, content: String): File?

    suspend fun listSnapshots(): List<SnapshotEntry>

    suspend fun readSnapshot(entry: SnapshotEntry): String?
}

/**
 * Hybrid Zero-PII Vault Repository (`v0.2.0`):
 * - Zero-permission app-private vault (`filesDir/tockslip_vault`) + opt-in SAF (`content://`) vault.
 * - Single-query SAF directory traversal, `(lastModified, size)` index cache, and `4 MiB` file size cap.
 * - Non-resurrection external-delete policy: clean buffers drop vanished files; dirty buffers save
 *   as a brand-new numbered slip so user edits are preserved without fighting cloud delete tombstones.
 * - Bounded 64-hash `knownOwnWriteHashes` + 30 s SAF settle window + 60 s failure-snapshot coalescing.
 */
class VaultRepository private constructor(
    private val defaultVaultDir: File,
    private val snapshotsDir: File,
    private val readSafPref: () -> String?,
    private val writeSafPref: (String?) -> Unit,
    private val saf: SafGateway,
    private val io: CoroutineDispatcher,
    private val clock: VaultClock,
) : SlipStore {

    constructor(
        context: Context,
        saf: SafGateway = AndroidSafGateway(context),
        io: CoroutineDispatcher = Dispatchers.IO,
        clock: VaultClock = SystemVaultClock,
    ) : this(
        defaultVaultDir = File(context.applicationContext.filesDir, "tockslip_vault").apply { mkdirs() },
        snapshotsDir = File(context.applicationContext.noBackupFilesDir, "tockslip_snapshots").apply { mkdirs() },
        readSafPref = {
            context.applicationContext
                .getSharedPreferences("tockslip_vault_prefs", Context.MODE_PRIVATE)
                .getString(KEY_SAF_TREE_URI, null)
        },
        writeSafPref = { value ->
            context.applicationContext
                .getSharedPreferences("tockslip_vault_prefs", Context.MODE_PRIVATE)
                .edit {
                    if (value == null) remove(KEY_SAF_TREE_URI) else putString(KEY_SAF_TREE_URI, value)
                }
        },
        saf = saf,
        io = io,
        clock = clock,
    )

    /** Test-friendly constructor requiring zero Android [Context] mocks on the JVM. */
    internal constructor(
        privateVaultDir: File,
        snapshotsDir: File,
        saf: SafGateway,
        io: CoroutineDispatcher = Dispatchers.IO,
        clock: VaultClock = SystemVaultClock,
        initialSafTreeUri: String? = null,
    ) : this(
        defaultVaultDir = privateVaultDir.apply { mkdirs() },
        snapshotsDir = snapshotsDir.apply { mkdirs() },
        readSafPref = PrefCell(initialSafTreeUri)::get,
        writeSafPref = {},
        saf = saf,
        io = io,
        clock = clock,
    )

    private class PrefCell(var value: String?) {
        fun get(): String? = value
    }

    private var inMemorySafOverride: String? = null
    private var useInMemorySafOverride: Boolean = false

    private class IndexedSlip(val lastModifiedMillis: Long, val sizeBytes: Long, val record: SlipRecord)

    private val listMutex = Mutex()
    private val indexCache = HashMap<String, IndexedSlip>()
    private var lastGoodListing: List<SlipRecord> = emptyList()

    private val failureSnapshotLock = Any()
    private var lastFailureSnapshot: File? = null
    private var lastFailureKey: String? = null
    private var lastFailureAtMillis: Long = 0L

    fun getSafTreeUriString(): String? {
        val raw = if (useInMemorySafOverride) inMemorySafOverride else readSafPref()
        return raw?.trim()?.takeIf { isUsableSafTreeUri(it) }
    }

    override fun isSafVaultSelected(): Boolean = getSafTreeUriString() != null

    override fun isProviderSyncing(): Boolean = isSafVaultSelected() && saf.isProviderLoading()

    override fun observeExternalChanges(activeSlip: SlipRecord?, onChanged: () -> Unit): Closeable {
        val treeUri = getSafTreeUriString()
        if (treeUri != null) {
            return saf.observeChanges(treeUri, activeSlip?.safUriString, onChanged)
        }
        return observePrivateVaultDirectories(onChanged)
    }

    fun persistSafTreeUriString(uriString: String) {
        if (!isUsableSafTreeUri(uriString)) return
        val previous = getSafTreeUriString()
        runCatching { saf.takePersistableAccess(uriString) }
        inMemorySafOverride = uriString
        useInMemorySafOverride = true
        runCatching { writeSafPref(uriString) }
        if (previous != null && previous != uriString) {
            runCatching { saf.releasePersistableAccess(previous) }
        }
    }

    private fun clearSafTreeUri() {
        inMemorySafOverride = null
        useInMemorySafOverride = true
        runCatching { writeSafPref(null) }
    }

    override suspend fun listSlips(): VaultListing =
        listSlips(forceProviderRefresh = false, activeRelativeFilename = null)

    override suspend fun listSlips(
        forceProviderRefresh: Boolean,
        activeRelativeFilename: String?,
    ): VaultListing = withContext(io) {
        listMutex.withLock {
            val treeUri = getSafTreeUriString()
            if (treeUri == null) {
                return@withLock indexPrivateVault(
                    safAccessLost = false,
                    activeRelativeFilename = activeRelativeFilename,
                )
            }
            if (!saf.hasPersistedAccess(treeUri)) {
                clearSafTreeUri()
                return@withLock indexPrivateVault(
                    safAccessLost = true,
                    activeRelativeFilename = activeRelativeFilename,
                )
            }
            try {
                if (forceProviderRefresh) {
                    runCatching { saf.requestRefresh(treeUri) }
                    runCatching { saf.requestRefresh(saf.rootDirectoryUri(treeUri)) }
                }
                indexSafVault(treeUri, activeRelativeFilename = activeRelativeFilename)
            } catch (e: CancellationException) {
                throw e
            } catch (_: SecurityException) {
                clearSafTreeUri()
                indexPrivateVault(
                    safAccessLost = true,
                    activeRelativeFilename = activeRelativeFilename,
                )
            } catch (_: Exception) {
                VaultListing(slips = lastGoodListing, listingFailed = true)
            }
        }
    }

    override suspend fun reloadSlipIfExternallyChanged(slip: SlipRecord): SlipRecord? {
        return (pollActiveSlipExternalChange(slip, forceProviderRefresh = false) as? ActiveSlipPollResult.Updated)?.slip
    }

    override suspend fun pollActiveSlipExternalChange(
        slip: SlipRecord,
        forceProviderRefresh: Boolean,
    ): ActiveSlipPollResult = withContext(io) {
        try {
            if (forceProviderRefresh && slip.safUriString != null) {
                runCatching { saf.requestRefresh(slip.safUriString) }
                getSafTreeUriString()?.let { tree ->
                    runCatching { saf.requestRefresh(saf.rootDirectoryUri(tree)) }
                }
            }
            val currentBytes = readCurrentBytes(slip)
            val nowMillis = clock.nowMillis()
            if (currentBytes != null) {
                val diskHash = TockslipNativeBridge.nativeSha256Hex(currentBytes)
                if (isStaleSafOwnRead(diskHash, currentBytes.size, slip, nowMillis)) {
                    return@withContext ActiveSlipPollResult.Unchanged
                }
                val (updatedText, isLegacy) = decodeUtf8Strictly(currentBytes)
                invalidateCacheKey(cacheKeyFor(slip))
                return@withContext ActiveSlipPollResult.Updated(
                    slip.copy(
                        content = updatedText,
                        diskSha256 = diskHash,
                        isNonUTF8Legacy = isLegacy,
                        knownOwnWriteHashes = setOf(diskHash),
                        lastLocalWriteMillis = 0L,
                    ),
                )
            }

            // Backing document URI/file is missing: check whether an atomic temp-write + rename on desktop
            // replaced it under a new SAF document URI with the exact same relativeFilename.
            val listing = listSlips(
                forceProviderRefresh = forceProviderRefresh,
                activeRelativeFilename = slip.relativeFilename,
            )
            if (listing.listingFailed || listing.safAccessLost) {
                return@withContext ActiveSlipPollResult.Unchanged
            }
            val replacement = listing.slips.firstOrNull { it.relativeFilename == slip.relativeFilename }
            if (replacement != null) {
                val repByteCount = replacement.content.toByteArray(StandardCharsets.UTF_8).size
                return@withContext if (
                    replacement.id != slip.id ||
                    !isStaleSafOwnRead(replacement.diskSha256, repByteCount, slip, nowMillis)
                ) {
                    ActiveSlipPollResult.Updated(
                        replacement.copy(
                            knownOwnWriteHashes = setOf(replacement.diskSha256),
                            lastLocalWriteMillis = 0L,
                        ),
                    )
                } else {
                    ActiveSlipPollResult.Unchanged
                }
            }
            if (isWithinSafSettleWindow(slip, nowMillis)) {
                return@withContext ActiveSlipPollResult.Unchanged
            }
            ActiveSlipPollResult.Deleted
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            ActiveSlipPollResult.Unchanged
        }
    }

    override suspend fun createOrSaveSlip(
        existing: SlipRecord?,
        newBodyUtf8: String,
        existingFilenames: List<String>,
    ): SaveOutcome = withContext(io) {
        if (existing == null && newBodyUtf8.isEmpty()) {
            return@withContext SaveOutcome.FailedNotSaved(
                reason = "Empty buffer ignored (zero ghost files invariant).",
                emergencyBackupPath = "",
                benign = true,
            )
        }

        if (existing != null && existing.isNonUTF8Legacy) {
            return@withContext SaveOutcome.FailedNotSaved(
                reason = "Legacy non-UTF-8 file is read-only to prevent encoding corruption.",
                emergencyBackupPath = writeFailureSnapshot(existing.relativeFilename, newBodyUtf8),
            )
        }

        val now = clock.nowLocal()
        val bytes = newBodyUtf8.toByteArray(StandardCharsets.UTF_8)

        try {
            val newHash = TockslipNativeBridge.nativeSha256Hex(bytes)
            val dateYmd = now.year * 10000 + now.monthValue * 100 + now.dayOfMonth
            if (existing == null) {
                return@withContext SaveOutcome.Saved(
                    createNumberedSlip(now, dateYmd, bytes, newBodyUtf8, newHash, existingFilenames),
                )
            }

            val currentDiskBytes = readCurrentBytes(existing)
            val nowMillis = clock.nowMillis()
            val diskHash = currentDiskBytes?.let { TockslipNativeBridge.nativeSha256Hex(it) }

            when (
                decidePreWrite(
                    backingPresent = currentDiskBytes != null,
                    diskHash = diskHash,
                    diskByteCount = currentDiskBytes?.size ?: 0,
                    slip = existing,
                    nowMillis = nowMillis,
                    newBodyEqualsSaved = newBodyUtf8 == existing.content,
                    newBodyEmpty = newBodyUtf8.isEmpty(),
                )
            ) {
                PreWriteAction.NoOpCleanUnchanged -> SaveOutcome.Saved(existing)
                PreWriteAction.DropCleanExternallyDeleted -> SaveOutcome.ExternallyDeleted(existing.relativeFilename)
                PreWriteAction.PreserveDirtyBufferAsNewFile -> {
                    val created = createNumberedSlip(now, dateYmd, bytes, newBodyUtf8, newHash, existingFilenames)
                    SaveOutcome.RelocatedAfterExternalDelete(created, existing.relativeFilename)
                }
                PreWriteAction.ForkConflict -> {
                    val baseName = stripExistingConflictSuffix(existing.relativeFilename.substringAfterLast("/"))
                    val conflictName = TockslipNativeBridge.nativeFormatConflictFilename(
                        originalFilename = baseName,
                        hour24 = now.hour,
                        minute = now.minute,
                        second = now.second,
                    )
                    val forked = writeNewFile(
                        filename = conflictName,
                        bytes = bytes,
                        text = newBodyUtf8,
                        hash = newHash,
                        dateYmd = dateYmd,
                        siblingOf = existing,
                    )
                    SaveOutcome.ConflictForked(forked, existing.relativeFilename)
                }
                PreWriteAction.OverwriteInPlace -> {
                    overwriteExistingFile(existing, bytes)
                    invalidateCacheKey(cacheKeyFor(existing))
                    SaveOutcome.Saved(
                        existing.copy(
                            content = newBodyUtf8,
                            diskSha256 = newHash,
                            knownOwnWriteHashes = appendOwnHash(existing.knownOwnWriteHashes, newHash),
                            lastLocalWriteMillis = clock.nowMillis(),
                        ),
                    )
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            SaveOutcome.FailedNotSaved(
                reason = describeFailure(e),
                emergencyBackupPath = writeFailureSnapshot(
                    existing?.relativeFilename ?: "unsaved_slip.md",
                    newBodyUtf8,
                ),
            )
        }
    }

    override suspend fun renameSlip(slip: SlipRecord, newBaseFilename: String): SlipRecord? = withContext(io) {
        val cleanName = if (newBaseFilename.endsWith(".md")) newBaseFilename else "$newBaseFilename.md"
        if (cleanName == ".md" || cleanName.contains('/') || cleanName.contains('\\')) return@withContext null
        val currentBase = slip.relativeFilename.substringAfterLast("/")
        if (cleanName == currentBase) return@withContext slip

        val parentPrefix = slip.relativeFilename.substringBeforeLast("/", missingDelimiterValue = "")
        val newRelative = if (parentPrefix.isEmpty()) cleanName else "$parentPrefix/$cleanName"

        try {
            invalidateCacheKey(cacheKeyFor(slip))
            when {
                slip.safUriString != null -> {
                    val renamedUri = saf.rename(slip.safUriString, cleanName) ?: return@withContext null
                    slip.copy(
                        id = renamedUri,
                        relativeFilename = newRelative,
                        dateYmdInt = parseDateYmdFromFilename(cleanName),
                        safUriString = renamedUri,
                    )
                }
                slip.localFile != null -> {
                    val dest = File(slip.localFile.parentFile ?: defaultVaultDir, cleanName)
                    if (dest.exists()) return@withContext null
                    if (!slip.localFile.renameTo(dest)) return@withContext null
                    slip.copy(
                        id = newRelative,
                        relativeFilename = newRelative,
                        dateYmdInt = parseDateYmdFromFilename(cleanName),
                        localFile = dest,
                    )
                }
                else -> null
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    override suspend fun writeRollingSnapshot(filename: String, content: String): File? = withContext(io) {
        if (content.isEmpty()) return@withContext null
        runCatching { writeEmergencySnapshot(filename, content) }.getOrNull()
    }

    override suspend fun listSnapshots(): List<SnapshotEntry> = withContext(io) {
        snapshotsDir.listFiles { f -> f.isFile && f.name.endsWith(".md") }
            .orEmpty()
            .sortedByDescending { it.lastModified() }
            .take(50)
            .map { file ->
                SnapshotEntry(
                    filename = file.name,
                    lastModifiedMillis = file.lastModified(),
                    sizeBytes = file.length(),
                )
            }
    }

    override suspend fun readSnapshot(entry: SnapshotEntry): String? = withContext(io) {
        val target = File(snapshotsDir, File(entry.filename).name)
        if (!target.exists() || !target.isFile) return@withContext null
        runCatching { decodeUtf8Strictly(target.readBytes()).first }.getOrNull()
    }

    override suspend fun deleteSlipSafely(slip: SlipRecord, latestBody: String): DeleteOutcome = withContext(io) {
        val recoverable = latestBody.ifEmpty { slip.content }
        val backupName = if (recoverable.isEmpty()) {
            ""
        } else {
            val backup = runCatching {
                writeEmergencySnapshot("deleted_${slip.relativeFilename}", recoverable)
            }.getOrNull()
                ?: return@withContext DeleteOutcome.Failed(
                    "Could not write recovery snapshot; deletion aborted to prevent data loss.",
                )
            backup.name
        }

        try {
            invalidateCacheKey(cacheKeyFor(slip))
            when {
                slip.safUriString != null -> {
                    val removed = runCatching { saf.delete(slip.safUriString) }.getOrDefault(false) ||
                        !saf.exists(slip.safUriString)
                    if (removed) {
                        DeleteOutcome.Deleted(backupSnapshotName = backupName)
                    } else {
                        DeleteOutcome.Failed("SAF provider declined delete for ${slip.relativeFilename}")
                    }
                }
                slip.localFile != null -> {
                    if (!slip.localFile.exists() || slip.localFile.delete()) {
                        DeleteOutcome.Deleted(backupSnapshotName = backupName)
                    } else {
                        DeleteOutcome.Failed("Could not remove ${slip.relativeFilename}")
                    }
                }
                else -> DeleteOutcome.Failed("Slip has no backing storage handle")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DeleteOutcome.Failed(describeFailure(e))
        }
    }

    private fun describeFailure(e: Exception): String {
        return when (e) {
            is SecurityException -> "Folder access was revoked. Re-select the SAF vault folder."
            else -> e.message?.takeIf { it.isNotBlank() } ?: "Disk write failed"
        }
    }

    private fun writeEmergencySnapshot(filename: String, content: String): File {
        val stamp = clock.nowLocal().format(DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss"))
        val safeBase = filename.replace(Regex("[^A-Za-z0-9._-]"), "_").take(48)
        val snap = File(snapshotsDir, "${stamp}_$safeBase.md")
        atomicWriteBytes(snap, content.toByteArray(StandardCharsets.UTF_8))
        pruneOldSnapshots(MAX_SNAPSHOT_FILES)
        return snap
    }

    private fun writeFailureSnapshot(filename: String, content: String): String {
        if (content.isEmpty()) return ""
        return try {
            synchronized(failureSnapshotLock) {
                val nowMillis = clock.nowMillis()
                val reusable = lastFailureSnapshot?.takeIf {
                    lastFailureKey == filename &&
                        (nowMillis - lastFailureAtMillis) < FAILURE_SNAPSHOT_COALESCE_MS &&
                        it.exists()
                }
                val snap = if (reusable != null) {
                    atomicWriteBytes(reusable, content.toByteArray(StandardCharsets.UTF_8))
                    reusable
                } else {
                    writeEmergencySnapshot(filename, content)
                }
                lastFailureSnapshot = snap
                lastFailureKey = filename
                lastFailureAtMillis = nowMillis
                snap.name
            }
        } catch (_: Exception) {
            ""
        }
    }

    private fun pruneOldSnapshots(maxKeep: Int) {
        val all = snapshotsDir.listFiles { f -> f.isFile && f.name.endsWith(".md") }
            .orEmpty()
            .sortedByDescending { it.lastModified() }
        if (all.size > maxKeep) {
            for (old in all.drop(maxKeep)) {
                runCatching { old.delete() }
            }
        }
    }

    private fun atomicWriteBytes(target: File, bytes: ByteArray) {
        val parent = target.parentFile ?: defaultVaultDir
        parent.mkdirs()
        val tmp = File(parent, ".${target.name}.tmp")
        tmp.outputStream().use { out ->
            out.write(bytes)
            out.flush()
            runCatching { out.fd.sync() }
        }
        if (!tmp.renameTo(target)) {
            target.writeBytes(bytes)
            runCatching { tmp.delete() }
        }
    }

    private fun cacheKeyFor(slip: SlipRecord): String {
        return slip.safUriString ?: "$PRIVATE_KEY_PREFIX${slip.relativeFilename}"
    }

    private suspend fun invalidateCacheKey(key: String) {
        listMutex.withLock {
            indexCache.remove(key)
        }
    }

    private fun observePrivateVaultDirectories(onChanged: () -> Unit): Closeable {
        return runCatching {
            val dirs = ArrayList<File>()
            val queue = ArrayDeque<File>()
            queue.add(defaultVaultDir)
            while (queue.isNotEmpty() && dirs.size < MAX_OBSERVED_LOCAL_DIRS) {
                val dir = queue.removeFirst()
                if (!dir.isDirectory) continue
                dirs.add(dir)
                for (child in dir.listFiles().orEmpty()) {
                    if (child.isDirectory && !child.name.startsWith(".")) {
                        queue.add(child)
                    }
                }
            }
            val mask = FileObserver.CLOSE_WRITE or
                FileObserver.MOVED_TO or
                FileObserver.MOVED_FROM or
                FileObserver.CREATE or
                FileObserver.DELETE or
                FileObserver.DELETE_SELF or
                FileObserver.MOVE_SELF
            val observers = dirs.map { dir ->
                object : FileObserver(dir, mask) {
                    override fun onEvent(event: Int, path: String?) {
                        if (path == null || !path.startsWith(".")) {
                            onChanged()
                        }
                    }
                }.also { it.startWatching() }
            }
            Closeable {
                for (obs in observers) {
                    runCatching { obs.stopWatching() }
                }
            }
        }.getOrDefault(Closeable {})
    }

    private fun indexPrivateVault(
        safAccessLost: Boolean,
        activeRelativeFilename: String? = null,
    ): VaultListing {
        val records = mutableListOf<Pair<Long, SlipRecord>>()
        val seenKeys = HashSet<String>()
        val queue = ArrayDeque<Pair<File, String>>()
        queue.add(defaultVaultDir to "")
        var visitedDirs = 0
        var skippedOversized = 0

        while (queue.isNotEmpty() && visitedDirs < MAX_VISIBLE_DIRS) {
            val (dir, relPrefix) = queue.removeFirst()
            visitedDirs += 1
            for (child in dir.listFiles().orEmpty()) {
                val name = child.name
                if (name.startsWith(".")) continue
                if (child.isDirectory) {
                    val nextPrefix = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    queue.add(child to nextPrefix)
                } else if (child.isFile && name.endsWith(".md")) {
                    val relPath = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    val size = child.length()
                    if (size > MAX_INDEXED_SLIP_BYTES) {
                        skippedOversized += 1
                        continue
                    }
                    val modified = child.lastModified()
                    val key = "$PRIVATE_KEY_PREFIX$relPath"
                    val isActiveFile = activeRelativeFilename != null && relPath == activeRelativeFilename
                    val cached = indexCache[key]
                    val record = if (
                        !isActiveFile &&
                        cached != null &&
                        cached.lastModifiedMillis == modified &&
                        cached.sizeBytes == size
                    ) {
                        cached.record
                    } else {
                        runCatching {
                            val bytes = child.readBytes()
                            val (text, isLegacy) = decodeUtf8Strictly(bytes)
                            SlipRecord(
                                id = relPath,
                                relativeFilename = relPath,
                                content = text,
                                diskSha256 = TockslipNativeBridge.nativeSha256Hex(bytes),
                                dateYmdInt = parseDateYmdFromFilename(name),
                                isNonUTF8Legacy = isLegacy,
                                localFile = child,
                            )
                        }.getOrNull() ?: continue
                    }
                    indexCache[key] = IndexedSlip(modified, size, record)
                    seenKeys.add(key)
                    records.add(modified to record)
                }
            }
        }
        indexCache.keys.retainAll(seenKeys)
        val sorted = records.sortedByDescending { it.first }.map { it.second }
        lastGoodListing = sorted
        return VaultListing(
            slips = sorted,
            safAccessLost = safAccessLost,
            skippedOversizedCount = skippedOversized,
        )
    }

    private fun indexSafVault(
        treeUri: String,
        activeRelativeFilename: String? = null,
    ): VaultListing {
        val records = mutableListOf<Pair<Long, SlipRecord>>()
        val seenKeys = HashSet<String>()
        val queue = ArrayDeque<Pair<String, String>>()
        val rootUri = saf.rootDirectoryUri(treeUri)
        queue.add(rootUri to "")
        var visitedDirs = 0
        var skippedOversized = 0

        while (queue.isNotEmpty() && visitedDirs < MAX_VISIBLE_DIRS) {
            val (dirUri, relPrefix) = queue.removeFirst()
            visitedDirs += 1
            val children = if (dirUri == rootUri) {
                saf.listChildren(treeUri, dirUri)
            } else {
                runCatching { saf.listChildren(treeUri, dirUri) }.getOrNull() ?: continue
            }
            for (entry in children) {
                val name = entry.name
                if (name.startsWith(".")) continue
                if (entry.isDirectory) {
                    val nextPrefix = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    queue.add(entry.uriString to nextPrefix)
                } else if (name.endsWith(".md")) {
                    if (entry.sizeBytes > MAX_INDEXED_SLIP_BYTES) {
                        skippedOversized += 1
                        continue
                    }
                    val relPath = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    val key = entry.uriString
                    val isActiveFile = activeRelativeFilename != null && relPath == activeRelativeFilename
                    val cached = indexCache[key]
                    val record = if (
                        !isActiveFile &&
                        cached != null &&
                        entry.lastModifiedMillis > 0L &&
                        entry.sizeBytes >= 0L &&
                        cached.lastModifiedMillis == entry.lastModifiedMillis &&
                        cached.sizeBytes == entry.sizeBytes &&
                        cached.record.relativeFilename == relPath
                    ) {
                        cached.record
                    } else {
                        readSafRecord(entry, key, relPath) ?: continue
                    }
                    indexCache[key] = IndexedSlip(entry.lastModifiedMillis, entry.sizeBytes, record)
                    seenKeys.add(key)
                    records.add(entry.lastModifiedMillis to record)
                }
            }
        }
        indexCache.keys.retainAll(seenKeys)
        val sorted = records.sortedByDescending { it.first }.map { it.second }
        lastGoodListing = sorted
        return VaultListing(slips = sorted, skippedOversizedCount = skippedOversized)
    }

    private fun readSafRecord(entry: SafEntry, key: String, relPath: String): SlipRecord? {
        return try {
            val bytes = safListedPayloadOrNull(saf.readBytes(entry.uriString)) ?: return null
            if (bytes.size > MAX_INDEXED_SLIP_BYTES) return null
            val (text, isLegacy) = decodeUtf8Strictly(bytes)
            SlipRecord(
                id = key,
                relativeFilename = relPath,
                content = text,
                diskSha256 = TockslipNativeBridge.nativeSha256Hex(bytes),
                dateYmdInt = parseDateYmdFromFilename(entry.name),
                isNonUTF8Legacy = isLegacy,
                safUriString = entry.uriString,
            )
        } catch (e: SecurityException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    private fun readCurrentBytes(slip: SlipRecord): ByteArray? {
        return when {
            slip.safUriString != null -> {
                saf.readBytes(slip.safUriString) ?: if (saf.exists(slip.safUriString)) {
                    throw IOException("SAF document exists but stream could not be read")
                } else {
                    null
                }
            }
            slip.localFile != null -> if (slip.localFile.exists()) slip.localFile.readBytes() else null
            else -> null
        }
    }

    private fun createNumberedSlip(
        now: LocalDateTime,
        dateYmd: Int,
        bytes: ByteArray,
        text: String,
        hash: String,
        existingFilenames: List<String>,
    ): SlipRecord {
        val line1 = text.lineSequence().firstOrNull().orEmpty()
        val takenLower = existingFilenames.mapTo(HashSet()) { it.substringAfterLast("/").lowercase() }
        val privateVault = getSafTreeUriString() == null
        var sequence = TockslipNativeBridge.nativeNextSequenceIndex(existingFilenames.joinToString("\n"))
        var filename: String
        var attempts = 0
        while (true) {
            filename = TockslipNativeBridge.nativeFormatFilename(
                year = now.year,
                month = now.monthValue,
                day = now.dayOfMonth,
                hour24 = now.hour,
                minute = now.minute,
                second = now.second,
                sequenceNum = sequence,
                rawLine1 = line1,
            )
            if (filename.isBlank()) throw IOException("Could not format slip filename")
            val collides = filename.lowercase() in takenLower ||
                (privateVault && File(defaultVaultDir, filename).exists())
            if (!collides || attempts >= MAX_NAME_COLLISION_RETRIES) break
            sequence += 1
            attempts += 1
        }
        return writeNewFile(filename, bytes, text, hash, dateYmd, siblingOf = null)
    }

    private fun writeNewFile(
        filename: String,
        bytes: ByteArray,
        text: String,
        hash: String,
        dateYmd: Int,
        siblingOf: SlipRecord?,
    ): SlipRecord {
        val treeUri = getSafTreeUriString()
        if (treeUri != null && siblingOf?.localFile == null) {
            val (createdUri, finalName) = saf.createFile(treeUri, filename)
            saf.writeBytes(createdUri, bytes)
            return SlipRecord(
                id = createdUri,
                relativeFilename = finalName,
                content = text,
                diskSha256 = hash,
                dateYmdInt = dateYmd,
                safUriString = createdUri,
                knownOwnWriteHashes = setOf(hash),
                lastLocalWriteMillis = clock.nowMillis(),
            )
        }
        val parentDir = siblingOf?.localFile?.parentFile ?: defaultVaultDir
        val relPrefix = siblingOf?.relativeFilename?.substringBeforeLast("/", missingDelimiterValue = "").orEmpty()
        val file = uniqueLocalFile(parentDir, filename)
        atomicWriteBytes(file, bytes)
        val relative = if (relPrefix.isEmpty()) file.name else "$relPrefix/${file.name}"
        return SlipRecord(
            id = relative,
            relativeFilename = relative,
            content = text,
            diskSha256 = hash,
            dateYmdInt = dateYmd,
            localFile = file,
            knownOwnWriteHashes = setOf(hash),
            lastLocalWriteMillis = clock.nowMillis(),
        )
    }

    private fun uniqueLocalFile(dir: File, filename: String): File {
        var candidate = File(dir, filename)
        var n = 2
        val stem = filename.removeSuffix(".md")
        while (candidate.exists() && n <= MAX_NAME_COLLISION_RETRIES) {
            candidate = File(dir, "$stem-$n.md")
            n += 1
        }
        return candidate
    }

    private fun overwriteExistingFile(slip: SlipRecord, bytes: ByteArray) {
        when {
            slip.safUriString != null -> saf.writeBytes(slip.safUriString, bytes)
            slip.localFile != null -> atomicWriteBytes(slip.localFile, bytes)
            else -> error("Slip has neither SAF URI nor local file backing")
        }
    }

    companion object {
        private const val KEY_SAF_TREE_URI = "saf_tree_uri"
        private const val PRIVATE_KEY_PREFIX = "private:"
        private const val MAX_VISIBLE_DIRS = 256
        private const val MAX_OBSERVED_LOCAL_DIRS = 64
        private const val MAX_SNAPSHOT_FILES = 100
        private const val MAX_NAME_COLLISION_RETRIES = 500
        private const val FAILURE_SNAPSHOT_COALESCE_MS = 60_000L
        internal const val MAX_OWN_WRITE_HASHES = 64
        internal const val SAF_EMPTY_SETTLE_WINDOW_MS = 30_000L
        internal const val MAX_INDEXED_SLIP_BYTES = 4L * 1024L * 1024L
        private val CONFLICT_SUFFIX_REGEX = Regex("(_conflict_\\d{2}_\\d{2}_\\d{2})+(\\.md)$", RegexOption.IGNORE_CASE)

        internal fun isWithinSafSettleWindow(slip: SlipRecord, nowMillis: Long): Boolean {
            return slip.safUriString != null &&
                slip.lastLocalWriteMillis > 0L &&
                (nowMillis - slip.lastLocalWriteMillis) < SAF_EMPTY_SETTLE_WINDOW_MS
        }

        internal fun isStaleSafOwnRead(
            diskHash: String,
            diskByteCount: Int,
            slip: SlipRecord,
            nowMillis: Long,
        ): Boolean {
            if (diskHash == slip.diskSha256) return true
            if (isWithinSafSettleWindow(slip, nowMillis)) {
                if (diskHash in slip.knownOwnWriteHashes) return true
                if (diskByteCount == 0) return true
            }
            return false
        }

        /**
         * Canonical pre-write policy:
         * - Missing backing file within 30 s SAF settle window -> OverwriteInPlace.
         * - Missing backing file outside settle window -> never resurrect deleted path:
         *   clean/empty buffer -> DropCleanExternallyDeleted; dirty buffer -> PreserveDirtyBufferAsNewFile.
         * - Present backing file matching own write / stale cache -> NoOpCleanUnchanged or OverwriteInPlace.
         * - Present backing file with unknown external hash -> NoOpCleanUnchanged (if clean) or ForkConflict (if dirty).
         */
        internal fun decidePreWrite(
            backingPresent: Boolean,
            diskHash: String?,
            diskByteCount: Int,
            slip: SlipRecord,
            nowMillis: Long,
            newBodyEqualsSaved: Boolean,
            newBodyEmpty: Boolean,
        ): PreWriteAction {
            if (!backingPresent) {
                if (isWithinSafSettleWindow(slip, nowMillis)) {
                    return if (newBodyEqualsSaved) PreWriteAction.NoOpCleanUnchanged else PreWriteAction.OverwriteInPlace
                }
                return if (newBodyEmpty || newBodyEqualsSaved) {
                    PreWriteAction.DropCleanExternallyDeleted
                } else {
                    PreWriteAction.PreserveDirtyBufferAsNewFile
                }
            }
            val hash = diskHash ?: return PreWriteAction.NoOpCleanUnchanged
            if (isStaleSafOwnRead(hash, diskByteCount, slip, nowMillis)) {
                return if (newBodyEqualsSaved) {
                    PreWriteAction.NoOpCleanUnchanged
                } else {
                    PreWriteAction.OverwriteInPlace
                }
            }
            if (newBodyEqualsSaved || newBodyEmpty) {
                return PreWriteAction.NoOpCleanUnchanged
            }
            return PreWriteAction.ForkConflict
        }

        /** Null means the SAF provider stream could not be opened; callers skip that document. */
        internal fun safListedPayloadOrNull(read: ByteArray?): ByteArray? = read

        /** Only `content://` tree URIs are valid Storage Access Framework vault grants. */
        internal fun isUsableSafTreeUri(raw: String?): Boolean {
            val value = raw?.trim().orEmpty()
            return value.startsWith("content://")
        }

        internal fun appendOwnHash(known: Set<String>, hash: String): Set<String> {
            if (hash in known) return known
            val merged = LinkedHashSet<String>(known)
            merged.add(hash)
            if (merged.size <= MAX_OWN_WRITE_HASHES) return merged
            return LinkedHashSet(merged.toList().takeLast(MAX_OWN_WRITE_HASHES))
        }

        internal fun stripExistingConflictSuffix(filename: String): String {
            return CONFLICT_SUFFIX_REGEX.replace(filename, "$2")
        }

        internal fun decodeUtf8Strictly(bytes: ByteArray): Pair<String, Boolean> {
            return try {
                val decoder = StandardCharsets.UTF_8
                    .newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                decoder.decode(ByteBuffer.wrap(bytes)).toString() to false
            } catch (_: CharacterCodingException) {
                String(bytes, StandardCharsets.ISO_8859_1) to true
            }
        }

        internal fun parseDateYmdFromFilename(filename: String): Int {
            val base = filename.substringAfterLast("/")
            val parts = base.split("_")
            if (parts.size < 3) return 0
            val year = parts[0].toIntOrNull() ?: return 0
            val day = parts[1].toIntOrNull() ?: return 0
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
                else -> return 0
            }
            if (day !in 1..31 || year !in 1970..9999) return 0
            return year * 10000 + month * 100 + day
        }
    }
}
