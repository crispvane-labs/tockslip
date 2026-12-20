// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import android.app.Application
import android.content.Intent
import android.graphics.Color as AndroidColor
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FindInPage
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.FormatListNumbered
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PushPin
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.Tag
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.viewmodel.CreationExtras
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import org.crispvane.tockslip.core.NoteFindReplaceEngine
import org.crispvane.tockslip.core.NoteStatsCounter
import org.crispvane.tockslip.core.VaultTagsIndex
import org.crispvane.tockslip.session.SlipEditorSession
import org.crispvane.tockslip.storage.SnapshotEntry
import org.crispvane.tockslip.ui.InertMarkdownEditor
import org.crispvane.tockslip.ui.MasterSearchSheetContent
import org.crispvane.tockslip.ui.OfflineHelpSheetContent
import org.crispvane.tockslip.ui.SnapshotRecoverySheetContent
import org.crispvane.tockslip.ui.TagsIndexSheetContent
import org.crispvane.tockslip.ui.TockslipTheme
import org.crispvane.tockslip.ui.readClipboardAsPlainUtf8
import org.crispvane.tockslip.ui.tockslipNewNoteButtonColor
import org.crispvane.tockslip.widget.TockslipWidgetContract

class MainActivity : ComponentActivity() {
    private val viewModel: TockslipViewModel by viewModels {
        viewModelFactory {
            initializer {
                val app = checkNotNull(this[APPLICATION_KEY]) as Application
                TockslipViewModel(app, createSavedStateHandle())
            }
        }
    }

    private var openSearchTrigger by mutableIntStateOf(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleWidgetIntent(intent)
        setContent {
            val darkTheme = viewModel.darkModeOverride ?: isSystemInDarkTheme()
            DisposableEffect(darkTheme) {
                enableEdgeToEdge(
                    statusBarStyle = if (darkTheme) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    },
                    navigationBarStyle = if (darkTheme) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    },
                )
                onDispose {}
            }
            TockslipTheme(darkTheme = darkTheme) {
                TockslipRootScreen(
                    session = viewModel.session,
                    darkTheme = darkTheme,
                    showWordCharStatusBar = viewModel.showWordCharStatusBar,
                    showLineNumbers = viewModel.showLineNumbers,
                    hideMarkdownSyntax = viewModel.hideMarkdownSyntax,
                    pinnedSlipIds = viewModel.pinnedSlipIds,
                    openSearchTrigger = openSearchTrigger,
                    onToggleDarkMode = viewModel::setDarkModeEnabled,
                    onToggleWordCharStatusBar = viewModel::setWordCharStatusBarVisible,
                    onToggleLineNumbers = viewModel::setLineNumbersVisible,
                    onToggleHideMarkdownSyntax = viewModel::setHideMarkdownSyntaxEnabled,
                    onTogglePinSlip = viewModel::togglePinSlip,
                    currentSafTreeUri = {
                        viewModel.repository.getSafTreeUriString()?.let { runCatching { it.toUri() }.getOrNull() }
                    },
                    onSafFolderSelected = viewModel::onSafFolderSelected,
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleWidgetIntent(intent)
    }

    private fun handleWidgetIntent(incoming: Intent?) {
        val action = incoming?.getStringExtra(TockslipWidgetContract.EXTRA_WIDGET_ACTION) ?: return
        when (action) {
            TockslipWidgetContract.ACTION_NEW_SLIP -> viewModel.session.startNewBlankSlip()
            TockslipWidgetContract.ACTION_OPEN_SEARCH -> openSearchTrigger += 1
            TockslipWidgetContract.ACTION_OPEN_SLIP -> {
                val slipId = incoming.getStringExtra(TockslipWidgetContract.EXTRA_SLIP_ID)
                if (!slipId.isNullOrBlank()) {
                    viewModel.session.openSlipById(slipId)
                }
            }
        }
    }

    private companion object {
        val APPLICATION_KEY: CreationExtras.Key<Application> =
            ViewModelProvider.AndroidViewModelFactory.APPLICATION_KEY
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TockslipRootScreen(
    session: SlipEditorSession,
    darkTheme: Boolean,
    showWordCharStatusBar: Boolean = true,
    showLineNumbers: Boolean = true,
    hideMarkdownSyntax: Boolean = false,
    pinnedSlipIds: Set<String> = emptySet(),
    openSearchTrigger: Int = 0,
    onToggleDarkMode: (Boolean) -> Unit,
    onToggleWordCharStatusBar: (Boolean) -> Unit = {},
    onToggleLineNumbers: (Boolean) -> Unit = {},
    onToggleHideMarkdownSyntax: (Boolean) -> Unit = {},
    onTogglePinSlip: (String) -> Unit = {},
    currentSafTreeUri: () -> Uri?,
    onSafFolderSelected: (Uri) -> Unit,
) {
    val context = LocalContext.current
    val activeSlip = session.activeSlip
    val editorValue = session.editorValue
    val safActive = session.safActive
    val notSavedBanner = session.banner

    var showSearchSheet by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(openSearchTrigger) {
        if (openSearchTrigger > 0) showSearchSheet = true
    }
    var showHelpSheet by rememberSaveable { mutableStateOf(false) }
    var showSnapshotsSheet by rememberSaveable { mutableStateOf(false) }
    var showTagsSheet by rememberSaveable { mutableStateOf(false) }
    var tagsSaveStatus by remember { mutableStateOf<String?>(null) }
    var showDeleteConfirm by rememberSaveable { mutableStateOf(false) }
    var showRenameDialog by rememberSaveable { mutableStateOf(false) }
    var showOverflowMenu by remember { mutableStateOf(false) }
    var renameDraft by rememberSaveable { mutableStateOf("") }

    var showInNoteFindBar by rememberSaveable { mutableStateOf(false) }
    var inNoteFindQuery by rememberSaveable { mutableStateOf("") }
    var inNoteReplaceText by rememberSaveable { mutableStateOf("") }
    var inNoteCaseSensitive by rememberSaveable { mutableStateOf(false) }
    var inNoteCurrentMatchIdx by rememberSaveable { mutableIntStateOf(-1) }

    val tagsMarkdown = remember(session.searchResults, showTagsSheet) {
        if (showTagsSheet) {
            val tags = VaultTagsIndex.collectAlphabeticalHashtags(session.searchResults)
            VaultTagsIndex.formattedReadOnlyTagsText(tags)
        } else {
            ""
        }
    }

    val saveTagsLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/markdown"),
    ) { uri ->
        if (uri != null) {
            val ok = runCatching {
                context.contentResolver.openOutputStream(uri)?.use { out ->
                    out.write(tagsMarkdown.toByteArray(Charsets.UTF_8))
                }
            }.isSuccess
            tagsSaveStatus = if (ok) "Saved Tags Markdown note." else "Unable to save Tags Markdown note."
        }
    }

    fun startNewBlankSlip() = session.startNewBlankSlip()

    fun openSnapshotsSheet() {
        session.loadSnapshots()
        showSnapshotsSheet = true
    }

    fun openRenameDialog() {
        if (session.activeSlip == null) return
        renameDraft = session.renameDraftForActiveSlip()
        showRenameDialog = true
    }

    fun pastePlainFromClipboard() {
        val plain = runCatching { readClipboardAsPlainUtf8(context) }.getOrNull() ?: return
        session.pastePlainText(plain)
    }

    val safLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocumentTree(),
    ) { uri ->
        if (uri != null) onSafFolderSelected(uri)
    }

    DisposableEffect(session) {
        session.setForegroundLiveSyncActive(true)
        onDispose { session.setForegroundLiveSyncActive(false) }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        session.setForegroundLiveSyncActive(true)
        session.forceSyncNow()
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) {
        session.setForegroundLiveSyncActive(false)
        session.flush()
    }

    val inNoteMatches = remember(editorValue.text, inNoteFindQuery, inNoteCaseSensitive) {
        NoteFindReplaceEngine.matchRanges(inNoteFindQuery, editorValue.text, inNoteCaseSensitive)
    }
    val inNoteMatchCount = inNoteMatches.size
    val liveWordCharStatus = remember(editorValue.text, showWordCharStatusBar) {
        if (showWordCharStatusBar) NoteStatsCounter.formattedStatusText(editorValue.text) else ""
    }

    fun selectInNoteMatch(index: Int) {
        if (index !in inNoteMatches.indices) return
        inNoteCurrentMatchIdx = index
        val r = inNoteMatches[index]
        session.onEditorValueChange(editorValue.copy(selection = TextRange(r.first, r.last + 1)))
    }

    fun findNextInNote() {
        val next = NoteFindReplaceEngine.nextMatchIndex(inNoteMatches, editorValue.selection.max) ?: return
        selectInNoteMatch(next)
    }

    fun findPrevInNote() {
        val prev = NoteFindReplaceEngine.previousMatchIndex(inNoteMatches, editorValue.selection.min) ?: return
        selectInNoteMatch(prev)
    }

    fun replaceCurrentInNote() {
        if (inNoteFindQuery.isEmpty() || session.isReadOnly) return
        val selStart = editorValue.selection.min.coerceIn(0, editorValue.text.length)
        val selEnd = editorValue.selection.max.coerceIn(selStart, editorValue.text.length)
        val selectedSlice = editorValue.text.substring(selStart, selEnd)
        val matchesSel = selectedSlice.isNotEmpty() && selectedSlice.equals(inNoteFindQuery, ignoreCase = !inNoteCaseSensitive)
        if (!matchesSel) {
            findNextInNote()
            return
        }
        val updated = buildString {
            append(editorValue.text, 0, selStart)
            append(inNoteReplaceText)
            append(editorValue.text, selEnd, editorValue.text.length)
        }
        val newCursor = selStart + inNoteReplaceText.length
        session.onEditorValueChange(TextFieldValue(text = updated, selection = TextRange(newCursor, newCursor)))
    }

    fun replaceAllInNote() {
        if (inNoteFindQuery.isEmpty() || session.isReadOnly) return
        val (updated, count) = NoteFindReplaceEngine.replacingAll(
            query = inNoteFindQuery,
            replacement = inNoteReplaceText,
            text = editorValue.text,
            caseSensitive = inNoteCaseSensitive,
        )
        if (count > 0) {
            session.onEditorValueChange(TextFieldValue(text = updated, selection = TextRange(updated.length)))
            inNoteCurrentMatchIdx = -1
        }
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
                        modifier = Modifier
                            .padding(end = 4.dp)
                            .border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(6.dp))
                            .clickable(onClickLabel = "Sync vault now") { session.forceSyncNow() }
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                    Box {
                        IconButton(
                            onClick = { showOverflowMenu = true },
                            modifier = Modifier.testTag("overflow-menu-button"),
                        ) {
                            Icon(
                                Icons.Default.MoreVert,
                                contentDescription = "More options and settings",
                            )
                        }
                        DropdownMenu(
                            expanded = showOverflowMenu,
                            onDismissRequest = { showOverflowMenu = false },
                            containerColor = MaterialTheme.colorScheme.surface,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        ) {
                            val switchColors = SwitchDefaults.colors(
                                checkedThumbColor = MaterialTheme.colorScheme.onPrimary,
                                checkedTrackColor = MaterialTheme.colorScheme.primary,
                                checkedBorderColor = MaterialTheme.colorScheme.outline,
                                uncheckedThumbColor = MaterialTheme.colorScheme.outline,
                                uncheckedTrackColor = MaterialTheme.colorScheme.surface,
                                uncheckedBorderColor = MaterialTheme.colorScheme.outline,
                            )
                            DropdownMenuItem(
                                text = { Text("Dark Mode") },
                                leadingIcon = {
                                    Icon(
                                        if (darkTheme) Icons.Default.DarkMode else Icons.Default.LightMode,
                                        contentDescription = null,
                                    )
                                },
                                trailingIcon = {
                                    Switch(checked = darkTheme, onCheckedChange = null, colors = switchColors)
                                },
                                modifier = Modifier.testTag("dark-mode-toggle"),
                                onClick = { onToggleDarkMode(!darkTheme) },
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
                                text = { Text("Find & Replace in Note") },
                                leadingIcon = { Icon(Icons.Default.FindInPage, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showInNoteFindBar = !showInNoteFindBar
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Hide Markdown Syntax") },
                                leadingIcon = { Icon(Icons.Default.VisibilityOff, contentDescription = null) },
                                trailingIcon = {
                                    Switch(checked = hideMarkdownSyntax, onCheckedChange = null, colors = switchColors)
                                },
                                onClick = { onToggleHideMarkdownSyntax(!hideMarkdownSyntax) },
                            )
                            DropdownMenuItem(
                                text = { Text("Line Numbers") },
                                leadingIcon = { Icon(Icons.Default.FormatListNumbered, contentDescription = null) },
                                trailingIcon = {
                                    Switch(checked = showLineNumbers, onCheckedChange = null, colors = switchColors)
                                },
                                onClick = { onToggleLineNumbers(!showLineNumbers) },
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
                                text = { Text("Master Search") },
                                leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showSearchSheet = true
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Offline Help & Privacy Policy") },
                                leadingIcon = { Icon(Icons.AutoMirrored.Filled.HelpOutline, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    showHelpSheet = true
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
                            val activeIsPinned = activeSlip != null && activeSlip.id in pinnedSlipIds
                            DropdownMenuItem(
                                text = { Text(if (activeIsPinned) "Unpin Current Slip" else "Pin Current Slip") },
                                leadingIcon = { Icon(Icons.Default.PushPin, contentDescription = null) },
                                enabled = activeSlip != null,
                                onClick = {
                                    showOverflowMenu = false
                                    activeSlip?.let { onTogglePinSlip(it.id) }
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
                                text = { Text("Select SAF Vault Folder") },
                                leadingIcon = { Icon(Icons.Default.FolderOpen, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    runCatching { safLauncher.launch(currentSafTreeUri()) }
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Sync Vault Now") },
                                leadingIcon = { Icon(Icons.Default.Sync, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    session.forceSyncNow()
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Tags (A–Z)") },
                                leadingIcon = { Icon(Icons.Default.Tag, contentDescription = null) },
                                onClick = {
                                    showOverflowMenu = false
                                    tagsSaveStatus = null
                                    showTagsSheet = true
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("Word & Character Count Status Bar") },
                                leadingIcon = { Icon(Icons.Default.TextFields, contentDescription = null) },
                                trailingIcon = {
                                    Switch(checked = showWordCharStatusBar, onCheckedChange = null, colors = switchColors)
                                },
                                onClick = { onToggleWordCharStatusBar(!showWordCharStatusBar) },
                            )
                        }
                    }
                }
                if (showInNoteFindBar) {
                    val monoBtnColors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.onBackground,
                        contentColor = MaterialTheme.colorScheme.background,
                    )
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            OutlinedTextField(
                                value = inNoteFindQuery,
                                onValueChange = {
                                    inNoteFindQuery = it
                                    inNoteCurrentMatchIdx = -1
                                },
                                placeholder = { Text("Find") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            val shownIdx = if (inNoteCurrentMatchIdx in inNoteMatches.indices) inNoteCurrentMatchIdx + 1 else 0
                            Text(
                                text = "$shownIdx/$inNoteMatchCount",
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.labelSmall,
                            )
                            TextButton(onClick = { findPrevInNote() }) { Text("Prev") }
                            TextButton(onClick = { findNextInNote() }) { Text("Next") }
                            TextButton(onClick = { inNoteCaseSensitive = !inNoteCaseSensitive }) {
                                Text(if (inNoteCaseSensitive) "✓ Aa" else "Aa")
                            }
                            IconButton(onClick = {
                                showInNoteFindBar = false
                                inNoteFindQuery = ""
                                inNoteReplaceText = ""
                                inNoteCurrentMatchIdx = -1
                            }) {
                                Icon(Icons.Default.Close, contentDescription = "Close find and replace")
                            }
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            OutlinedTextField(
                                value = inNoteReplaceText,
                                onValueChange = { inNoteReplaceText = it },
                                placeholder = { Text("Replace") },
                                singleLine = true,
                                modifier = Modifier.weight(1f),
                            )
                            Button(
                                onClick = { replaceCurrentInNote() },
                                shape = RoundedCornerShape(8.dp),
                                colors = monoBtnColors,
                            ) { Text("Replace") }
                            Button(
                                onClick = { replaceAllInNote() },
                                shape = RoundedCornerShape(8.dp),
                                colors = monoBtnColors,
                            ) { Text("All") }
                        }
                    }
                }
                if (notSavedBanner != null) {
                    Surface(
                        color = MaterialTheme.colorScheme.error,
                        contentColor = MaterialTheme.colorScheme.onError,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClickLabel = "Dismiss message") { session.dismissBanner() },
                    ) {
                        Text(
                            text = notSavedBanner,
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        )
                    }
                }
                HorizontalDivider(
                    thickness = 1.dp,
                    color = MaterialTheme.colorScheme.outline,
                )
            }
        },
        bottomBar = {
            Surface(
                color = MaterialTheme.colorScheme.surface,
                modifier = Modifier
                    .fillMaxWidth()
                    .navigationBarsPadding(),
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    HorizontalDivider(
                        thickness = 1.dp,
                        color = MaterialTheme.colorScheme.outline,
                    )
                    if (showWordCharStatusBar) {
                        Text(
                            text = liveWordCharStatus,
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onBackground,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 4.dp),
                        )
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = MaterialTheme.colorScheme.outline,
                        )
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 8.dp, vertical = 6.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        FilledIconButton(
                            onClick = { startNewBlankSlip() },
                            colors = IconButtonDefaults.filledIconButtonColors(
                                containerColor = tockslipNewNoteButtonColor(darkTheme),
                                contentColor = Color.White,
                            ),
                            modifier = Modifier.testTag("new-slip-button"),
                        ) {
                            Icon(Icons.Default.Add, contentDescription = "Create new note")
                        }
                    }
                }
            }
        },
    ) { innerPadding ->
        InertMarkdownEditor(
            value = editorValue,
            onValueChange = session::onEditorValueChange,
            focusTrigger = session.focusTrigger,
            readOnly = session.isReadOnly,
            showLineNumbers = showLineNumbers,
            hideMarkdownSyntax = hideMarkdownSyntax,
            modifier = Modifier.padding(innerPadding),
        )
    }

    if (showSearchSheet) {
        ModalBottomSheet(
            onDismissRequest = { showSearchSheet = false },
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ) {
            HorizontalDivider(thickness = 1.dp, color = MaterialTheme.colorScheme.outline)
            MasterSearchSheetContent(
                query = session.searchQuery,
                onQueryChange = session::onSearchQueryChange,
                slips = session.searchResults,
                pinnedSlipIds = pinnedSlipIds,
                onTogglePinSlip = onTogglePinSlip,
                onSelectSlip = { selected ->
                    session.openSlip(selected)
                    showSearchSheet = false
                },
            )
        }
    }

    if (showTagsSheet) {
        ModalBottomSheet(
            onDismissRequest = { showTagsSheet = false },
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ) {
            HorizontalDivider(thickness = 1.dp, color = MaterialTheme.colorScheme.outline)
            TagsIndexSheetContent(
                tagsMarkdown = tagsMarkdown,
                statusMessage = tagsSaveStatus,
                onSaveTagsClick = {
                    runCatching { saveTagsLauncher.launch(VaultTagsIndex.defaultExportFilename()) }
                },
            )
        }
    }

    if (showSnapshotsSheet) {
        ModalBottomSheet(
            onDismissRequest = { showSnapshotsSheet = false },
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ) {
            HorizontalDivider(thickness = 1.dp, color = MaterialTheme.colorScheme.outline)
            SnapshotRecoverySheetContent(
                snapshots = session.snapshots,
                onRestoreSnapshot = { entry: SnapshotEntry ->
                    session.restoreSnapshot(entry)
                    showSnapshotsSheet = false
                },
            )
        }
    }

    if (showHelpSheet) {
        ModalBottomSheet(
            onDismissRequest = { showHelpSheet = false },
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ) {
            HorizontalDivider(thickness = 1.dp, color = MaterialTheme.colorScheme.outline)
            OfflineHelpSheetContent()
        }
    }

    if (showRenameDialog && activeSlip != null) {
        AlertDialog(
            onDismissRequest = { showRenameDialog = false },
            containerColor = MaterialTheme.colorScheme.surface,
            titleContentColor = MaterialTheme.colorScheme.onSurface,
            textContentColor = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(28.dp)),
            title = { Text("Rename Slip") },
            text = {
                Column {
                    OutlinedTextField(
                        value = renameDraft,
                        onValueChange = { renameDraft = it },
                        singleLine = true,
                        placeholder = { Text("7-OS safe title slug") },
                    )
                    Text(
                        text = "Date, time, and sequence prefix are preserved automatically.",
                        style = MaterialTheme.typography.labelSmall,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showRenameDialog = false
                        session.renameActiveSlip(renameDraft)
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
        AlertDialog(
            onDismissRequest = { showDeleteConfirm = false },
            containerColor = MaterialTheme.colorScheme.surface,
            titleContentColor = MaterialTheme.colorScheme.onSurface,
            textContentColor = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(28.dp)),
            title = { Text("Delete Slip Safely?") },
            text = {
                Text("A recovery snapshot of ${activeSlip.relativeFilename} will be saved locally before removing it.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDeleteConfirm = false
                        session.deleteActiveSlip()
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
