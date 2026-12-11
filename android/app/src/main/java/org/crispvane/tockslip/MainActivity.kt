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
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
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
    var editorText by remember { mutableStateOf("") }
    var focusTrigger by remember { mutableIntStateOf(0) }
    var autoSlugPendingForSlipId by remember { mutableStateOf<String?>(null) }
    var notSavedBanner by remember { mutableStateOf<String?>(null) }

    var showSearchSheet by remember { mutableStateOf(false) }
    var showHelpSheet by remember { mutableStateOf(false) }
    var showSnapshotsSheet by remember { mutableStateOf(false) }
    var showDeleteConfirm by remember { mutableStateOf(false) }
    var showRenameDialog by remember { mutableStateOf(false) }
    var renameDraft by remember { mutableStateOf("") }

    var showInNoteFindBar by remember { mutableStateOf(false) }
    var inNoteFindQuery by remember { mutableStateOf("") }

    var searchQuery by remember { mutableStateOf("") }
    var safActive by remember { mutableStateOf(repository.getSafTreeUri() != null) }

    fun startNewBlankSlip() {
        activeSlip = null
        autoSlugPendingForSlipId = null
        editorText = ""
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
        editorText = if (editorText.isEmpty()) plain else "$editorText$plain"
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
            if (current != null && editorText == current.content) {
                val updated = repository.reloadSlipIfExternallyChanged(current)
                if (updated != null) {
                    activeSlip = updated
                    editorText = updated.content
                }
            }
        }
    }

    // Debounced auto-save preserving zero ghost files & SHA-256 conflict safety.
    LaunchedEffect(editorText, activeSlip?.id) {
        if (editorText.isEmpty() && activeSlip == null) return@LaunchedEffect
        delay(600)
        val wasNew = activeSlip == null
        val outcome = repository.createOrSaveSlip(
            existing = activeSlip,
            newBodyUtf8 = editorText,
            existingFilenames = slips.map { it.relativeFilename },
        )
        when (outcome) {
            is SaveOutcome.Saved -> {
                activeSlip = outcome.slip
                if (wasNew) {
                    autoSlugPendingForSlipId = outcome.slip.id
                }
                notSavedBanner = null
                slips = repository.listSlips()
            }
            is SaveOutcome.ConflictForked -> {
                activeSlip = outcome.forkedSlip
                autoSlugPendingForSlipId = null
                notSavedBanner = "External sync change detected. Saved conflict fork: ${outcome.forkedSlip.relativeFilename}"
                slips = repository.listSlips()
            }
            is SaveOutcome.FailedNotSaved -> {
                if (outcome.emergencyBackupPath.isNotEmpty()) {
                    notSavedBanner = "NOT SAVED: ${outcome.reason} (Emergency backup: ${outcome.emergencyBackupPath})"
                }
            }
        }
    }

    // One-time 1.5 s session auto-slug refinement for newly created slips without blurring focus.
    LaunchedEffect(editorText, autoSlugPendingForSlipId) {
        val current = activeSlip ?: return@LaunchedEffect
        if (autoSlugPendingForSlipId != current.id) return@LaunchedEffect
        val line1 = editorText.lineSequence().firstOrNull().orEmpty()
        if (line1.isBlank()) return@LaunchedEffect
        delay(1500)
        val slug = TockslipNativeBridge.nativeSanitizeSlug(line1)
        if (slug.isBlank()) return@LaunchedEffect
        val currentBase = current.relativeFilename.substringAfterLast("/")
        val prefix = extractTimestampAndSeqPrefix(currentBase) ?: return@LaunchedEffect
        val refinedName = "${prefix}_${slug}.md"
        val renamed = repository.renameSlip(current, refinedName)
        if (renamed != null) {
            activeSlip = renamed
            autoSlugPendingForSlipId = null
            slips = repository.listSlips()
        }
    }

    // 5-minute rolling local recovery snapshot.
    LaunchedEffect(activeSlip?.id) {
        while (true) {
            delay(5 * 60 * 1000L)
            if (editorText.isNotEmpty()) {
                repository.writeRollingSnapshot(
                    filename = activeSlip?.relativeFilename ?: "draft.md",
                    content = editorText,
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

    val inNoteMatchCount = remember(editorText, inNoteFindQuery) {
        if (inNoteFindQuery.isEmpty()) 0 else countLiteralOccurrences(editorText, inNoteFindQuery)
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
                        event.key == Key.Backspace && activeSlip != null -> {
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
                        .padding(horizontal = 16.dp, vertical = 10.dp),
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
                    )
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
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = { startNewBlankSlip() }) {
                        Icon(Icons.Default.Add, contentDescription = "New blank slip")
                    }
                    IconButton(onClick = { showSearchSheet = true }) {
                        Icon(Icons.Default.Search, contentDescription = "Master Search")
                    }
                    IconButton(onClick = { pastePlainFromClipboard() }) {
                        Icon(Icons.Default.ContentPaste, contentDescription = "Paste plain UTF-8 text")
                    }
                    IconButton(onClick = { openSnapshotsSheet() }) {
                        Icon(Icons.Default.History, contentDescription = "Local recovery snapshots")
                    }
                    IconButton(onClick = { safLauncher.launch(repository.getSafTreeUri()) }) {
                        Icon(Icons.Default.FolderOpen, contentDescription = "Select SAF vault folder")
                    }
                    IconButton(
                        onClick = { showDeleteConfirm = true },
                        enabled = activeSlip != null,
                    ) {
                        Icon(Icons.Default.DeleteOutline, contentDescription = "Delete slip safely")
                    }
                    IconButton(onClick = { showHelpSheet = true }) {
                        Icon(Icons.Default.HelpOutline, contentDescription = "Offline Help and Privacy Policy")
                    }
                }
            }
        },
    ) { innerPadding ->
        InertMarkdownEditor(
            text = editorText,
            onTextChange = { editorText = it },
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
                    activeSlip = selected
                    autoSlugPendingForSlipId = null
                    editorText = selected.content
                    notSavedBanner = null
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
                            activeSlip = null
                            autoSlugPendingForSlipId = null
                            editorText = restored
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
                                val renamed = repository.renameSlip(target, "$sanitized.md")
                                if (renamed != null) {
                                    activeSlip = renamed
                                    autoSlugPendingForSlipId = null
                                    slips = repository.listSlips()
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
                            when (val res = repository.deleteSlipSafely(target)) {
                                is DeleteOutcome.Deleted -> {
                                    startNewBlankSlip()
                                    slips = repository.listSlips()
                                }
                                is DeleteOutcome.Failed -> {
                                    notSavedBanner = "DELETE FAILED: ${res.reason}"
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

private fun extractTimestampAndSeqPrefix(baseFilename: String): String? {
    // Matches YYYY_DD_MMM_HH_mm_ss_AM_<N> (8 underscore-separated segments)
    val stem = baseFilename.removeSuffix(".md")
    val parts = stem.split("_")
    if (parts.size < 8) return null
    return parts.take(8).joinToString("_")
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
