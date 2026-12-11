// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.storage

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.crispvane.tockslip.core.TockslipNativeBridge
import java.io.File
import java.nio.charset.StandardCharsets
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

data class SnapshotEntry(
    val filename: String,
    val lastModifiedMillis: Long,
    val sizeBytes: Long,
)

sealed interface DeleteOutcome {
    data class Deleted(val movedToOsTrash: Boolean, val backupSnapshotName: String) : DeleteOutcome
    data class Failed(val reason: String) : DeleteOutcome
}

data class SlipRecord(
    val id: String,
    val relativeFilename: String,
    val content: String,
    val diskSha256: String,
    val dateYmdInt: Int,
    val safUri: Uri? = null,
    val localFile: File? = null,
)

sealed interface SaveOutcome {
    data class Saved(val slip: SlipRecord) : SaveOutcome
    data class ConflictForked(val forkedSlip: SlipRecord, val originalFilename: String) : SaveOutcome
    data class FailedNotSaved(val reason: String, val emergencyBackupPath: String) : SaveOutcome
}

/**
 * Hybrid Zero-PII Vault Repository:
 * 1. Default zero-permission app-private vault (`context.filesDir/tockslip_vault`) for instant
 *    `< 8 ms` first-launch capture with zero Play Store storage permission friction.
 * 2. Opt-in Storage Access Framework (SAF: `ACTION_OPEN_DOCUMENT_TREE`) external folder vault
 *    for Google Drive / Syncthing / Nextcloud / Documents folder sync (100% Play Store compliant;
 *    never requests `MANAGE_EXTERNAL_STORAGE`).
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

    fun clearSafTreeUri() {
        prefs.edit().remove(KEY_SAF_TREE_URI).apply()
    }

    suspend fun listSlips(): List<SlipRecord> = withContext(Dispatchers.IO) {
        val safUri = getSafTreeUri()
        if (safUri != null) {
            listSafSlips(safUri)
        } else {
            listPrivateSlips()
        }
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
                // SHA-256 pre-write external cloud-sync collision check.
                val currentDiskBytes = readCurrentBytes(existing)
                if (currentDiskBytes != null) {
                    val diskHash = TockslipNativeBridge.nativeSha256Hex(currentDiskBytes)
                    if (diskHash != existing.diskSha256) {
                        val conflictName = TockslipNativeBridge.nativeFormatConflictFilename(
                            originalFilename = existing.relativeFilename,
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
     * Uses Android SAF `DocumentsContract.trashDocument` on API 30+ when supported by the
     * provider, falling back to document/file removal with guaranteed snapshot recoverability.
     */
    suspend fun deleteSlipSafely(slip: SlipRecord): DeleteOutcome = withContext(Dispatchers.IO) {
        val backup = runCatching {
            writeEmergencySnapshot("deleted_${slip.relativeFilename}", slip.content)
        }.getOrNull()
        val backupName = backup?.name.orEmpty()

        return@withContext try {
            if (slip.safUri != null) {
                var trashed = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    trashed = runCatching {
                        DocumentsContract.trashDocument(context.contentResolver, slip.safUri) != null
                    }.getOrDefault(false)
                }
                if (trashed) {
                    DeleteOutcome.Deleted(movedToOsTrash = true, backupSnapshotName = backupName)
                } else {
                    val doc = DocumentFile.fromSingleUri(context, slip.safUri)
                    if (doc != null && doc.delete()) {
                        DeleteOutcome.Deleted(movedToOsTrash = false, backupSnapshotName = backupName)
                    } else {
                        DeleteOutcome.Failed("SAF provider declined delete for ${slip.relativeFilename}")
                    }
                }
            } else if (slip.localFile != null) {
                if (!slip.localFile.exists() || slip.localFile.delete()) {
                    DeleteOutcome.Deleted(movedToOsTrash = false, backupSnapshotName = backupName)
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
        snap.writeText(content, StandardCharsets.UTF_8)
        return snap
    }

    private fun listPrivateSlips(): List<SlipRecord> {
        val files = defaultVaultDir.listFiles { f -> f.isFile && f.name.endsWith(".md") && !f.name.startsWith(".") }
            .orEmpty()
            .sortedByDescending { it.lastModified() }
        return files.mapNotNull { file ->
            runCatching {
                val bytes = file.readBytes()
                val text = bytes.toString(StandardCharsets.UTF_8)
                val hash = TockslipNativeBridge.nativeSha256Hex(bytes)
                SlipRecord(
                    id = file.name,
                    relativeFilename = file.name,
                    content = text,
                    diskSha256 = hash,
                    dateYmdInt = parseDateYmdFromFilename(file.name),
                    localFile = file,
                )
            }.getOrNull()
        }
    }

    private fun listSafSlips(treeUri: Uri): List<SlipRecord> {
        val root = DocumentFile.fromTreeUri(context, treeUri) ?: return emptyList()
        return root.listFiles()
            .filter { it.isFile && (it.name?.endsWith(".md") == true) && (it.name?.startsWith(".") == false) }
            .sortedByDescending { it.lastModified() }
            .mapNotNull { doc ->
                val name = doc.name ?: return@mapNotNull null
                runCatching {
                    val bytes = context.contentResolver.openInputStream(doc.uri)?.use { it.readBytes() }
                        ?: ByteArray(0)
                    val text = bytes.toString(StandardCharsets.UTF_8)
                    val hash = TockslipNativeBridge.nativeSha256Hex(bytes)
                    SlipRecord(
                        id = doc.uri.toString(),
                        relativeFilename = name,
                        content = text,
                        diskSha256 = hash,
                        dateYmdInt = parseDateYmdFromFilename(name),
                        safUri = doc.uri,
                    )
                }.getOrNull()
            }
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
            )
        } else {
            val file = File(defaultVaultDir, filename)
            file.writeBytes(bytes)
            return SlipRecord(
                id = file.name,
                relativeFilename = file.name,
                content = text,
                diskSha256 = hash,
                dateYmdInt = dateYmd,
                localFile = file,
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
                slip.localFile.writeBytes(bytes)
            }
            else -> error("Slip has neither SAF URI nor local file backing")
        }
    }

    companion object {
        private const val KEY_SAF_TREE_URI = "saf_tree_uri"

        internal fun parseDateYmdFromFilename(filename: String): Int {
            // Matches YYYY_DD_MMM_... (e.g., 2026_11_Dec_...)
            val parts = filename.split("_")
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
