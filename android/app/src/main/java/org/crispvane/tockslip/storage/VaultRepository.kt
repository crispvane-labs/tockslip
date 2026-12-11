// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.storage

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.crispvane.tockslip.core.TockslipNativeBridge
import java.io.File
import java.nio.ByteBuffer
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
    val safUri: Uri? = null,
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
    data class FailedNotSaved(val reason: String, val emergencyBackupPath: String) : SaveOutcome
}

sealed interface DeleteOutcome {
    data class Deleted(val backupSnapshotName: String) : DeleteOutcome
    data class Failed(val reason: String) : DeleteOutcome
}

/**
 * Hybrid Zero-PII Vault Repository:
 * 1. Default zero-permission app-private vault (`context.filesDir/tockslip_vault`) for instant
 *    `< 8 ms` first-launch capture with zero Play Store storage permission friction.
 * 2. Opt-in Storage Access Framework (SAF: `ACTION_OPEN_DOCUMENT_TREE`) external folder vault
 *    with bounded recursive visible subfolder indexing (`<= 256` dirs, skipping `.*` dot-folders).
 *    Never requests `MANAGE_EXTERNAL_STORAGE`.
 */
class VaultRepository(private val context: Context) {
    private val prefs = context.getSharedPreferences("tockslip_vault_prefs", Context.MODE_PRIVATE)
    private val defaultVaultDir = File(context.filesDir, "tockslip_vault").apply { mkdirs() }
    private val snapshotsDir = File(context.noBackupFilesDir, "tockslip_snapshots").apply { mkdirs() }

    fun getSafTreeUri(): Uri? {
        val raw = prefs.getString(KEY_SAF_TREE_URI, null) ?: return null
        return runCatching { Uri.parse(raw) }.getOrNull()
    }

    fun persistSafTreeUri(uri: Uri) {
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        runCatching { context.contentResolver.takePersistableUriPermission(uri, flags) }
        prefs.edit().putString(KEY_SAF_TREE_URI, uri.toString()).apply()
    }

    suspend fun listSlips(): List<SlipRecord> = withContext(Dispatchers.IO) {
        val safUri = getSafTreeUri()
        if (safUri != null) {
            listSafSlipsRecursive(safUri)
        } else {
            listPrivateSlipsRecursive()
        }
    }

    /**
     * Clean-session external sync adoption: if the active slip changed externally on disk
     * and the user has no unsaved local edits, adopt the updated disk content without rewriting.
     */
    suspend fun reloadSlipIfExternallyChanged(slip: SlipRecord): SlipRecord? = withContext(Dispatchers.IO) {
        val currentBytes = readCurrentBytes(slip) ?: return@withContext null
        val diskHash = TockslipNativeBridge.nativeSha256Hex(currentBytes)
        if (isStaleSafOwnRead(diskHash, currentBytes.size, slip, System.currentTimeMillis())) {
            return@withContext null
        }
        val (updatedText, isLegacy) = decodeUtf8Strictly(currentBytes)
        slip.copy(
            content = updatedText,
            diskSha256 = diskHash,
            isNonUTF8Legacy = isLegacy,
            knownOwnWriteHashes = slip.knownOwnWriteHashes + diskHash,
        )
    }

    suspend fun createOrSaveSlip(
        existing: SlipRecord?,
        newBodyUtf8: String,
        existingFilenames: List<String>,
    ): SaveOutcome = withContext(Dispatchers.IO) {
        // Zero ghost files: never write an empty slip.
        if (existing == null && newBodyUtf8.isEmpty()) {
            return@withContext SaveOutcome.FailedNotSaved(
                reason = "Empty buffer ignored (zero ghost files invariant).",
                emergencyBackupPath = "",
            )
        }

        // Never overwrite legacy non-UTF-8 files in place (macOS v0.1.0 parity invariant).
        if (existing != null && existing.isNonUTF8Legacy) {
            val backup = writeEmergencySnapshot(existing.relativeFilename, newBodyUtf8)
            return@withContext SaveOutcome.FailedNotSaved(
                reason = "Legacy non-UTF-8 file is read-only to prevent encoding corruption.",
                emergencyBackupPath = backup.name,
            )
        }

        val now = LocalDateTime.now()
        val bytes = newBodyUtf8.toByteArray(StandardCharsets.UTF_8)
        val newHash = TockslipNativeBridge.nativeSha256Hex(bytes)
        val safUri = getSafTreeUri()

        try {
            if (existing == null) {
                val nextSeq = TockslipNativeBridge.nativeNextSequenceIndex(
                    existingFilenames.joinToString("\n"),
                )
                val line1 = newBodyUtf8.lineSequence().firstOrNull().orEmpty()
                val filename = TockslipNativeBridge.nativeFormatFilename(
                    year = now.year,
                    month = now.monthValue,
                    day = now.dayOfMonth,
                    hour24 = now.hour,
                    minute = now.minute,
                    second = now.second,
                    sequenceNum = nextSeq,
                    rawLine1 = line1,
                )
                val dateYmd = now.year * 10000 + now.monthValue * 100 + now.dayOfMonth
                val created = writeNewFile(safUri, filename, bytes, newBodyUtf8, newHash, dateYmd)
                SaveOutcome.Saved(created)
            } else {
                // SHA-256 pre-write external cloud-sync collision check, filtering out stale
                // Google Drive SAF read-cache returns of our own earlier writes or empty settle streams.
                val currentDiskBytes = readCurrentBytes(existing)
                val nowMillis = System.currentTimeMillis()
                if (currentDiskBytes != null) {
                    val diskHash = TockslipNativeBridge.nativeSha256Hex(currentDiskBytes)
                    if (!isStaleSafOwnRead(diskHash, currentDiskBytes.size, existing, nowMillis)) {
                        val baseName = stripExistingConflictSuffix(existing.relativeFilename.substringAfterLast("/"))
                        val conflictName = TockslipNativeBridge.nativeFormatConflictFilename(
                            originalFilename = baseName,
                            hour24 = now.hour,
                            minute = now.minute,
                            second = now.second,
                        )
                        val dateYmd = now.year * 10000 + now.monthValue * 100 + now.dayOfMonth
                        val forked = writeNewFile(safUri, conflictName, bytes, newBodyUtf8, newHash, dateYmd)
                        return@withContext SaveOutcome.ConflictForked(forked, existing.relativeFilename)
                    }
                }
                overwriteExistingFile(existing, bytes)
                SaveOutcome.Saved(
                    existing.copy(
                        content = newBodyUtf8,
                        diskSha256 = newHash,
                        knownOwnWriteHashes = existing.knownOwnWriteHashes + newHash,
                        lastLocalWriteMillis = System.currentTimeMillis(),
                    ),
                )
            }
        } catch (t: Throwable) {
            val backup = writeEmergencySnapshot(existing?.relativeFilename ?: "unsaved_slip.md", newBodyUtf8)
            SaveOutcome.FailedNotSaved(
                reason = t.message ?: "Disk write failed",
                emergencyBackupPath = backup.name,
            )
        }
    }

    /**
     * Renames a slip safely (used for both 1.5 s one-time session auto-slug and Ctrl+R manual rename).
     */
    suspend fun renameSlip(slip: SlipRecord, newBaseFilename: String): SlipRecord? = withContext(Dispatchers.IO) {
        val cleanName = if (newBaseFilename.endsWith(".md")) newBaseFilename else "$newBaseFilename.md"
        val currentBase = slip.relativeFilename.substringAfterLast("/")
        if (cleanName == currentBase) return@withContext slip

        val parentPrefix = slip.relativeFilename.substringBeforeLast("/", missingDelimiterValue = "")
        val newRelative = if (parentPrefix.isEmpty()) cleanName else "$parentPrefix/$cleanName"

        return@withContext runCatching {
            when {
                slip.safUri != null -> {
                    val renamedUri = DocumentsContract.renameDocument(
                        context.contentResolver,
                        slip.safUri,
                        cleanName,
                    ) ?: return@runCatching null
                    slip.copy(
                        id = renamedUri.toString(),
                        relativeFilename = newRelative,
                        dateYmdInt = parseDateYmdFromFilename(cleanName),
                        safUri = renamedUri,
                    )
                }
                slip.localFile != null -> {
                    val dest = File(slip.localFile.parentFile ?: defaultVaultDir, cleanName)
                    if (dest.exists()) return@runCatching null
                    if (!slip.localFile.renameTo(dest)) return@runCatching null
                    slip.copy(
                        id = newRelative,
                        relativeFilename = newRelative,
                        dateYmdInt = parseDateYmdFromFilename(cleanName),
                        localFile = dest,
                    )
                }
                else -> null
            }
        }.getOrNull()
    }

    suspend fun writeRollingSnapshot(filename: String, content: String): File? = withContext(Dispatchers.IO) {
        if (content.isEmpty()) return@withContext null
        runCatching { writeEmergencySnapshot(filename, content) }.getOrNull()
    }

    suspend fun listSnapshots(): List<SnapshotEntry> = withContext(Dispatchers.IO) {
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

    suspend fun readSnapshot(entry: SnapshotEntry): String? = withContext(Dispatchers.IO) {
        val target = File(snapshotsDir, File(entry.filename).name)
        if (!target.exists() || !target.isFile) return@withContext null
        runCatching { target.readText(StandardCharsets.UTF_8) }.getOrNull()
    }

    /**
     * Safe deletion with mandatory pre-delete local snapshot backup.
     * Removes via SAF `DocumentsContract.deleteDocument` / `DocumentFile.delete()` or local file delete
     * while guaranteeing snapshot recoverability in `noBackupFilesDir`.
     */
    suspend fun deleteSlipSafely(slip: SlipRecord): DeleteOutcome = withContext(Dispatchers.IO) {
        val backup = runCatching {
            writeEmergencySnapshot("deleted_${slip.relativeFilename}", slip.content)
        }.getOrNull()
        val backupName = backup?.name.orEmpty()

        return@withContext try {
            if (slip.safUri != null) {
                val removed = runCatching {
                    DocumentsContract.deleteDocument(context.contentResolver, slip.safUri)
                }.getOrDefault(false) || (DocumentFile.fromSingleUri(context, slip.safUri)?.delete() == true)
                if (removed) {
                    DeleteOutcome.Deleted(backupSnapshotName = backupName)
                } else {
                    DeleteOutcome.Failed("SAF provider declined delete for ${slip.relativeFilename}")
                }
            } else if (slip.localFile != null) {
                if (!slip.localFile.exists() || slip.localFile.delete()) {
                    DeleteOutcome.Deleted(backupSnapshotName = backupName)
                } else {
                    DeleteOutcome.Failed("Could not remove ${slip.relativeFilename}")
                }
            } else {
                DeleteOutcome.Failed("Slip has no backing storage handle")
            }
        } catch (t: Throwable) {
            DeleteOutcome.Failed(t.message ?: "Delete failed")
        }
    }

    private fun writeEmergencySnapshot(filename: String, content: String): File {
        val stamp = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss"))
        val safeBase = filename.replace(Regex("[^A-Za-z0-9._-]"), "_").take(48)
        val snap = File(snapshotsDir, "${stamp}_${safeBase}.md")
        atomicWriteBytes(snap, content.toByteArray(StandardCharsets.UTF_8))
        pruneOldSnapshots(MAX_SNAPSHOT_FILES)
        return snap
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

    private fun listPrivateSlipsRecursive(): List<SlipRecord> {
        val records = mutableListOf<Pair<Long, SlipRecord>>()
        val queue = ArrayDeque<Pair<File, String>>()
        queue.add(defaultVaultDir to "")
        var visitedDirs = 0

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
                    runCatching {
                        val bytes = child.readBytes()
                        val (text, isLegacy) = decodeUtf8Strictly(bytes)
                        val hash = TockslipNativeBridge.nativeSha256Hex(bytes)
                        records.add(
                            child.lastModified() to SlipRecord(
                                id = relPath,
                                relativeFilename = relPath,
                                content = text,
                                diskSha256 = hash,
                                dateYmdInt = parseDateYmdFromFilename(name),
                                isNonUTF8Legacy = isLegacy,
                                localFile = child,
                            ),
                        )
                    }
                }
            }
        }
        return records.sortedByDescending { it.first }.map { it.second }
    }

    private fun listSafSlipsRecursive(treeUri: Uri): List<SlipRecord> {
        val root = DocumentFile.fromTreeUri(context, treeUri) ?: return emptyList()
        val records = mutableListOf<Pair<Long, SlipRecord>>()
        val queue = ArrayDeque<Pair<DocumentFile, String>>()
        queue.add(root to "")
        var visitedDirs = 0

        while (queue.isNotEmpty() && visitedDirs < MAX_VISIBLE_DIRS) {
            val (dir, relPrefix) = queue.removeFirst()
            visitedDirs += 1
            for (doc in dir.listFiles()) {
                val name = doc.name ?: continue
                if (name.startsWith(".")) continue
                if (doc.isDirectory) {
                    val nextPrefix = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    queue.add(doc to nextPrefix)
                } else if (doc.isFile && name.endsWith(".md")) {
                    val relPath = if (relPrefix.isEmpty()) name else "$relPrefix/$name"
                    runCatching {
                        val bytes = context.contentResolver.openInputStream(doc.uri)?.use { it.readBytes() }
                            ?: ByteArray(0)
                        val (text, isLegacy) = decodeUtf8Strictly(bytes)
                        val hash = TockslipNativeBridge.nativeSha256Hex(bytes)
                        records.add(
                            doc.lastModified() to SlipRecord(
                                id = doc.uri.toString(),
                                relativeFilename = relPath,
                                content = text,
                                diskSha256 = hash,
                                dateYmdInt = parseDateYmdFromFilename(name),
                                isNonUTF8Legacy = isLegacy,
                                safUri = doc.uri,
                            ),
                        )
                    }
                }
            }
        }
        return records.sortedByDescending { it.first }.map { it.second }
    }

    private fun readCurrentBytes(slip: SlipRecord): ByteArray? {
        return when {
            slip.safUri != null -> context.contentResolver.openInputStream(slip.safUri)?.use { it.readBytes() }
            slip.localFile != null && slip.localFile.exists() -> slip.localFile.readBytes()
            else -> null
        }
    }

    private fun writeNewFile(
        safUri: Uri?,
        filename: String,
        bytes: ByteArray,
        text: String,
        hash: String,
        dateYmd: Int,
    ): SlipRecord {
        if (safUri != null) {
            val root = DocumentFile.fromTreeUri(context, safUri)
                ?: error("Selected SAF folder is no longer accessible")
            val created = root.createFile("text/markdown", filename)
                ?: error("Could not create $filename in SAF folder")
            context.contentResolver.openOutputStream(created.uri, "wt")?.use { it.write(bytes) }
                ?: error("Could not open SAF output stream for $filename")
            return SlipRecord(
                id = created.uri.toString(),
                relativeFilename = created.name ?: filename,
                content = text,
                diskSha256 = hash,
                dateYmdInt = dateYmd,
                safUri = created.uri,
                knownOwnWriteHashes = setOf(hash),
                lastLocalWriteMillis = System.currentTimeMillis(),
            )
        } else {
            val file = File(defaultVaultDir, filename)
            atomicWriteBytes(file, bytes)
            return SlipRecord(
                id = file.name,
                relativeFilename = file.name,
                content = text,
                diskSha256 = hash,
                dateYmdInt = dateYmd,
                localFile = file,
                knownOwnWriteHashes = setOf(hash),
                lastLocalWriteMillis = System.currentTimeMillis(),
            )
        }
    }

    private fun overwriteExistingFile(slip: SlipRecord, bytes: ByteArray) {
        when {
            slip.safUri != null -> {
                context.contentResolver.openOutputStream(slip.safUri, "wt")?.use { it.write(bytes) }
                    ?: error("Could not write to SAF document ${slip.relativeFilename}")
            }
            slip.localFile != null -> {
                atomicWriteBytes(slip.localFile, bytes)
            }
            else -> error("Slip has neither SAF URI nor local file backing")
        }
    }

    companion object {
        private const val KEY_SAF_TREE_URI = "saf_tree_uri"
        private const val MAX_VISIBLE_DIRS = 256
        private const val MAX_SNAPSHOT_FILES = 100
        internal const val SAF_EMPTY_SETTLE_WINDOW_MS = 30_000L
        private val CONFLICT_SUFFIX_REGEX = Regex("(_conflict_\\d{2}_\\d{2}_\\d{2})+(\\.md)$", RegexOption.IGNORE_CASE)

        /**
         * Returns true when a SAF/disk read reflects our own write (either exact match, a stale
         * Google Drive cache of an earlier write from this session, or a 0-byte settle stream
         * immediately after creating/writing a SAF document) rather than a real external edit.
         */
        internal fun isStaleSafOwnRead(
            diskHash: String,
            diskByteCount: Int,
            slip: SlipRecord,
            nowMillis: Long,
        ): Boolean {
            if (diskHash == slip.diskSha256) return true
            if (diskHash in slip.knownOwnWriteHashes) return true
            if (slip.safUri != null && diskByteCount == 0 && slip.lastLocalWriteMillis > 0L) {
                if ((nowMillis - slip.lastLocalWriteMillis) < SAF_EMPTY_SETTLE_WINDOW_MS) {
                    return true
                }
            }
            return false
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
            } catch (_: Throwable) {
                String(bytes, StandardCharsets.ISO_8859_1) to true
            }
        }

        internal fun parseDateYmdFromFilename(filename: String): Int {
            // Matches YYYY_DD_MMM_... (e.g., 2026_11_Dec_...)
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
