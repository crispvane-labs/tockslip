// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FindInPage
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.crispvane.tockslip.core.TockslipNativeBridge
import org.crispvane.tockslip.storage.DeleteOutcome
import org.crispvane.tockslip.storage.SaveOutcome
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.SnapshotEntry
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.InertMarkdownEditor
import org.crispvane.tockslip.ui.MasterSearchSheetContent
import org.crispvane.tockslip.ui.OfflineHelpSheetContent
import org.crispvane.tockslip.ui.SnapshotRecoverySheetContent
import org.crispvane.tockslip.ui.TockslipTheme
import org.crispvane.tockslip.ui.insertPlainTextAtSelection
import org.crispvane.tockslip.ui.readClipboardAsPlainUtf8

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val repository = VaultRepository(applicationContext)
        setContent {
            TockslipTheme {
                TockslipRootScreen(repository = repository)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TockslipRootScreen(repository: VaultRepository) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var slips by remember { mutableStateOf<List<SlipRecord>>(emptyList()) }
    var snapshots by remember { mutableStateOf<List<SnapshotEntry>>(emptyList()) }
    var activeSlip by remember { mutableStateOf<SlipRecord?>(null) }
    var editorValue by remember { mutableStateOf(TextFieldValue("", TextRange.Zero)) }
    var focusTrigger by remember { mutableIntStateOf(0) }
    var autoSlugPendingForSlipId by remember { mutableStateOf<String?>(null) }
    var notSavedBanner by remember { mutableStateOf<String?>(null) }
    val saveMutex = remember { Mutex() }
    val latestEditorTextRef = remember { mutableStateOf("") }
    val activeSlipRef = remember { mutableStateOf<SlipRecord?>(null) }

    LaunchedEffect(editorValue.text) {
        latestEditorTextRef.value = editorValue.text
    }
    LaunchedEffect(activeSlip) {
        activeSlipRef.value = activeSlip
    }

    var showSearchSheet by remember { mutableStateOf(false) }
    var showHelpSheet by remember { mutableStateOf(false) }
    var showSnapshotsSheet by remember { mutableStateOf(false) }
    var showDeleteConfirm by remember { mutableStateOf(false) }
    var showRenameDialog by remember { mutableStateOf(false) }
    var showOverflowMenu by remember { mutableStateOf(false) }
    var renameDraft by remember { mutableStateOf("") }

    var showInNoteFindBar by remember { mutableStateOf(false) }
    var inNoteFindQuery by remember { mutableStateOf("") }

    var searchQuery by remember { mutableStateOf("") }
    var safActive by remember { mutableStateOf(repository.getSafTreeUri() != null) }

    fun upsertSlipInMemory(updated: SlipRecord, previousId: String? = null) {
        val filtered = slips.filterNot { it.id == updated.id || (previousId != null && it.id == previousId) }
        slips = listOf(updated) + filtered
    }

    fun removeSlipInMemory(targetId: String) {
        slips = slips.filterNot { it.id == targetId }
    }

    fun startNewBlankSlip() {
        activeSlip = null
        activeSlipRef.value = null
        autoSlugPendingForSlipId = null
        editorValue = TextFieldValue("", TextRange.Zero)
        latestEditorTextRef.value = ""
        notSavedBanner = null
        focusTrigger += 1
    }

    fun openSnapshotsSheet() {
        scope.launch {
            snapshots = repository.listSnapshots()
            showSnapshotsSheet = true
        }
    }

    fun openRenameDialog() {
        val current = activeSlip ?: return
        renameDraft = current.relativeFilename.substringAfterLast("/").removeSuffix(".md")
        showRenameDialog = true
    }

    fun pastePlainFromClipboard() {
        val plain = readClipboardAsPlainUtf8(context) ?: return
        editorValue = insertPlainTextAtSelection(editorValue, plain)
    }

    val safLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocumentTree(),
    ) { uri ->
        if (uri != null) {
            repository.persistSafTreeUri(uri)
            safActive = true
            scope.launch {
                slips = repository.listSlips()
            }
        }
    }

    LaunchedEffect(Unit) {
        slips = repository.listSlips()
        focusTrigger += 1
    }

    // Adopt clean external cloud-sync edits on app resume without rewriting disk.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        scope.launch {
            slips = repository.listSlips()
            val current = activeSlip
            if (current != null && editorValue.text == current.content) {
                val updated = repository.reloadSlipIfExternallyChanged(current)
                if (updated != null) {
                    activeSlip = updated
                    editorValue = TextFieldValue(updated.content, TextRange(updated.content.length))
                }
            }
        }
    }

    // Debounced trigger that dispatches into a non-cancelling Mutex save coordinator so
    // an in-flight Google Drive SAF createFile() is never cancelled or duplicated on fast typing.
    LaunchedEffect(editorValue.text) {
        val bodySnapshot = editorValue.text
        if (bodySnapshot.isEmpty() && activeSlipRef.value == null) return@LaunchedEffect
        delay(if (safActive) 1200L else 600L)
        scope.launch {
            saveMutex.withLock {
                val currentSlip = activeSlipRef.value
                val latestBody = latestEditorTextRef.value
                if (latestBody.isEmpty() && currentSlip == null) return@withLock
                if (currentSlip != null && currentSlip.content == latestBody) return@withLock
                val wasNew = currentSlip == null
                val outcome = repository.createOrSaveSlip(
                    existing = currentSlip,
                    newBodyUtf8 = latestBody,
                    existingFilenames = slips.map { it.relativeFilename },
                )
                when (outcome) {
                    is SaveOutcome.Saved -> {
                        val prevId = currentSlip?.id
                        activeSlipRef.value = outcome.slip
                        activeSlip = outcome.slip
                        if (wasNew) {
                            autoSlugPendingForSlipId = outcome.slip.id
                        }
                        notSavedBanner = null
                        upsertSlipInMemory(outcome.slip, previousId = prevId)
                    }
                    is SaveOutcome.ConflictForked -> {
                        activeSlipRef.value = outcome.forkedSlip
                        activeSlip = outcome.forkedSlip
                        autoSlugPendingForSlipId = null
                        notSavedBanner = "External sync change detected. Saved conflict fork: ${outcome.forkedSlip.relativeFilename}"
                        upsertSlipInMemory(outcome.forkedSlip)
                    }
                    is SaveOutcome.FailedNotSaved -> {
                        if (outcome.emergencyBackupPath.isNotEmpty()) {
                            notSavedBanner = "NOT SAVED: ${outcome.reason} (Emergency backup: ${outcome.emergencyBackupPath})"
                        }
                    }
                }
            }
        }
    }

    // One-time 1.5 s session auto-slug refinement strictly bounded to <= 98 UTF-8 bytes by Rust core.
    LaunchedEffect(editorValue.text, autoSlugPendingForSlipId) {
        val pendingId = autoSlugPendingForSlipId ?: return@LaunchedEffect
        val line1 = editorValue.text.lineSequence().firstOrNull().orEmpty()
        if (line1.isBlank()) return@LaunchedEffect
        delay(1500)
        scope.launch {
            saveMutex.withLock {
                val current = activeSlipRef.value ?: return@withLock
                if (autoSlugPendingForSlipId != current.id || pendingId != current.id) return@withLock
                val currentBase = current.relativeFilename.substringAfterLast("/")
                val parsed = parseTimestampAndSeqComponents(currentBase) ?: return@withLock
                val latestLine1 = latestEditorTextRef.value.lineSequence().firstOrNull().orEmpty()
                if (latestLine1.isBlank()) return@withLock
                val refinedName = TockslipNativeBridge.nativeFormatFilename(
                    year = parsed.year,
                    month = parsed.month,
                    day = parsed.day,
                    hour24 = parsed.hour24,
                    minute = parsed.minute,
                    second = parsed.second,
                    sequenceNum = parsed.sequence,
                    rawLine1 = latestLine1,
                )
                if (refinedName.isBlank() || refinedName == currentBase) {
                    autoSlugPendingForSlipId = null
                    return@withLock
                }
                val renamed = repository.renameSlip(current, refinedName)
                if (renamed != null) {
                    val prevId = current.id
                    activeSlipRef.value = renamed
                    activeSlip = renamed
                    autoSlugPendingForSlipId = null
                    upsertSlipInMemory(renamed, previousId = prevId)
                }
            }
        }
    }

    // 5-minute rolling local recovery snapshot.
    LaunchedEffect(activeSlip?.id) {
        while (true) {
            delay(5 * 60 * 1000L)
            if (editorValue.text.isNotEmpty()) {
                repository.writeRollingSnapshot(
                    filename = activeSlip?.relativeFilename ?: "draft.md",
                    content = editorValue.text,
                )
            }
        }
    }

    val filteredSlips = remember(slips, searchQuery) {
        if (searchQuery.isBlank()) {
            slips
        } else {
            slips.filter { slip ->
                runCatching {
                    TockslipNativeBridge.nativeMatchesQuery(
                        query = searchQuery,
                        relativeFilename = slip.relativeFilename,
                        dateYmdInt = slip.dateYmdInt,
                        bodyUtf8 = slip.content,
                    )
                }.getOrDefault(false)
            }
        }
    }

    val inNoteMatchCount = remember(editorValue.text, inNoteFindQuery) {
        if (inNoteFindQuery.isEmpty()) 0 else countLiteralOccurrences(editorValue.text, inNoteFindQuery)
    }

    Scaffold(
        modifier = Modifier
            .fillMaxSize()
            .imePadding()
            .onPreviewKeyEvent { event ->
                if (event.type == KeyEventType.KeyDown && event.isCtrlPressed) {
                    when {
                        event.key == Key.N && !event.isShiftPressed -> {
                            startNewBlankSlip()
                            true
                        }
                        event.key == Key.F && event.isShiftPressed -> {
                            showSearchSheet = true
                            true
                        }
                        event.key == Key.F && !event.isShiftPressed -> {
                            showInNoteFindBar = !showInNoteFindBar
                            true
                        }
                        event.key == Key.R && event.isShiftPressed -> {
                            openSnapshotsSheet()
                            true
                        }
                        event.key == Key.R && !event.isShiftPressed && activeSlip != null -> {
                            openRenameDialog()
                            true
                        }
                        // Use Ctrl+Shift+Backspace so standard Ctrl+Backspace deletes the previous word.
                        event.key == Key.Backspace && event.isShiftPressed && activeSlip != null -> {
                            showDeleteConfirm = true
                            true
                        }
                        else -> false
                    }
                } else {
                    false
                }
            },
        topBar = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surface)
                    .statusBarsPadding(),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = activeSlip?.relativeFilename ?: "New Slip (Air-Gapped)",
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .weight(1f)
                            .clickable(enabled = activeSlip != null) { openRenameDialog() },
                    )
                    Text(
                        text = if (safActive) "SAF Folder" else "Private Vault",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(end = 4.dp),
                    )
                    Box {
                        IconButton(onClick = { showOverflowMenu = true }) {
                            Icon(
                                Icons.Default.MoreVert,
                                contentDescription = "More options and settings",
                            )
                        }
                        DropdownMenu(
                            expanded = showOverflowMenu,
                            onDismissRequest = { showOverflowMenu = false },
                        ) {
                            DropdownMenuItem(
                                text = { Text("Master Search") },
                                leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showSearchSheet = true
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Find in Note") },
                                leadingIcon = { Icon(Icons.Default.FindInPage, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showInNoteFindBar = !showInNoteFindBar
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Paste Plain Text") },
                                leadingIcon = { Icon(Icons.Default.ContentPaste, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    pastePlainFromClipboard()
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Local Recovery Snapshots") },
                                leadingIcon = { Icon(Icons.Default.History, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    openSnapshotsSheet()
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Select SAF Vault Folder") },
                                leadingIcon = { Icon(Icons.Default.FolderOpen, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    safLauncher.launch(repository.getSafTreeUri())
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Rename Slip") },
                                leadingIcon = { Icon(Icons.Default.Edit, contentDescription = null) },
                                enabled = activeSlip != null,
                                onClick = {
                                    showOverflowMenu = false
                                    openRenameDialog()
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Delete Slip Safely") },
                                leadingIcon = { Icon(Icons.Default.DeleteOutline, contentDescription = null) },
                                enabled = activeSlip != null,
                                onClick = {
                                    showOverflowMenu = false
                                    showDeleteConfirm = true
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Offline Help & Privacy Policy") },
                                leadingIcon = { Icon(Icons.Default.HelpOutline, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showHelpSheet = true
                                },
                            )
                        }
                    }
                }
                if (showInNoteFindBar) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        OutlinedTextField(
                            value = inNoteFindQuery,
                            onValueChange = { inNoteFindQuery = it },
                            singleLine = true,
                            modifier = Modifier.weight(1f),
                            placeholder = { Text("Find in note (literal)") },
                        )
                        Text(
                            text = "$inNoteMatchCount",
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.labelMedium,
                        )
                        IconButton(onClick = {
                            showInNoteFindBar = false
                            inNoteFindQuery = ""
                        }) {
                            Icon(Icons.Default.Close, contentDescription = "Close in-note find")
                        }
                    }
                }
                if (notSavedBanner != null) {
                    Surface(
                        color = MaterialTheme.colorScheme.error,
                        contentColor = MaterialTheme.colorScheme.onError,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text(
                            text = notSavedBanner.orEmpty(),
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        )
                    }
                }
            }
        },
        bottomBar = {
            Surface(
                color = MaterialTheme.colorScheme.surface,
                tonalElevation = 2.dp,
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding(),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = { startNewBlankSlip() }) {
                        Icon(Icons.Default.Add, contentDescription = "Create new note")
                    }
                }
            }
        },
    ) { innerPadding ->
        InertMarkdownEditor(
            value = editorValue,
            onValueChange = { editorValue = it },
            focusTrigger = focusTrigger,
            modifier = Modifier.padding(innerPadding),
        )
    }

    if (showSearchSheet) {
        ModalBottomSheet(onDismissRequest = { showSearchSheet = false }) {
            MasterSearchSheetContent(
                query = searchQuery,
                onQueryChange = { searchQuery = it },
                slips = filteredSlips,
                onSelectSlip = { selected ->
                    activeSlipRef.value = selected
                    activeSlip = selected
                    autoSlugPendingForSlipId = null
                    latestEditorTextRef.value = selected.content
                    editorValue = TextFieldValue(selected.content, TextRange(selected.content.length))
                    notSavedBanner = if (selected.isNonUTF8Legacy) {
                        "READ-ONLY LEGACY FILE: Non-UTF-8 encoding detected; in-place overwrite disabled."
                    } else {
                        null
                    }
                    showSearchSheet = false
                },
            )
        }
    }

    if (showSnapshotsSheet) {
        ModalBottomSheet(onDismissRequest = { showSnapshotsSheet = false }) {
            SnapshotRecoverySheetContent(
                snapshots = snapshots,
                onRestoreSnapshot = { entry: SnapshotEntry ->
                    scope.launch {
                        val restored = repository.readSnapshot(entry)
                        if (restored != null) {
                            activeSlipRef.value = null
                            activeSlip = null
                            autoSlugPendingForSlipId = null
                            latestEditorTextRef.value = restored
                            editorValue = TextFieldValue(restored, TextRange(restored.length))
                            notSavedBanner = null
                        }
                        showSnapshotsSheet = false
                    }
                },
            )
        }
    }

    if (showHelpSheet) {
        ModalBottomSheet(onDismissRequest = { showHelpSheet = false }) {
            OfflineHelpSheetContent()
        }
    }

    if (showRenameDialog && activeSlip != null) {
        val target = activeSlip!!
        AlertDialog(
            onDismissRequest = { showRenameDialog = false },
            title = { Text("Rename Slip") },
            text = {
                OutlinedTextField(
                    value = renameDraft,
                    onValueChange = { renameDraft = it },
                    singleLine = true,
                    placeholder = { Text("7-OS safe filename stem") },
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showRenameDialog = false
                        val sanitized = TockslipNativeBridge.nativeSanitizeSlug(renameDraft)
                        if (sanitized.isNotBlank()) {
                            scope.launch {
                                saveMutex.withLock {
                                    val renamed = repository.renameSlip(target, "$sanitized.md")
                                    if (renamed != null) {
                                        val prevId = target.id
                                        activeSlipRef.value = renamed
                                        activeSlip = renamed
                                        autoSlugPendingForSlipId = null
                                        upsertSlipInMemory(renamed, previousId = prevId)
                                    }
                                }
                            }
                        }
                    },
                ) {
                    Text("Rename")
                }
            },
            dismissButton = {
                TextButton(onClick = { showRenameDialog = false }) {
                    Text("Cancel")
                }
            },
        )
    }

    if (showDeleteConfirm && activeSlip != null) {
        val target = activeSlip!!
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            title = { Text("Delete Slip Safely?") },
            text = {
                Text("A recovery snapshot of ${target.relativeFilename} will be saved locally before removing it.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDeleteConfirm = false
                        scope.launch {
                            saveMutex.withLock {
                                when (val res = repository.deleteSlipSafely(target)) {
                                    is DeleteOutcome.Deleted -> {
                                        removeSlipInMemory(target.id)
                                        startNewBlankSlip()
                                    }
                                    is DeleteOutcome.Failed -> {
                                        notSavedBanner = "DELETE FAILED: ${res.reason}"
                                    }
                                }
                            }
                        }
                    },
                ) {
                    Text("Delete Safely")
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeleteConfirm = false }) {
                    Text("Cancel")
                }
            },
        )
    }
}

internal data class SlipTimestampComponents(
    val year: Int,
    val month: Int,
    val day: Int,
    val hour24: Int,
    val minute: Int,
    val second: Int,
    val sequence: Long,
)

internal fun parseTimestampAndSeqComponents(baseFilename: String): SlipTimestampComponents? {
    // Matches YYYY_DD_MMM_HH_mm_ss_AM_<N>[_slug].md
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

internal fun countLiteralOccurrences(haystack: String, needle: String): Int {
    if (needle.isEmpty() || haystack.isEmpty()) return 0
    var count = 0
    var idx = 0
    while (true) {
        val found = haystack.indexOf(needle, startIndex = idx, ignoreCase = true)
        if (found < 0) break
        count += 1
        idx = found + needle.length
    }
    return count
}
