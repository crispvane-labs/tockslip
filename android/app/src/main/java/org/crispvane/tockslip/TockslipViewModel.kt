// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import android.app.Application
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.crispvane.tockslip.session.SlipEditorSession
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.widget.TockslipWidgetContract

/**
 * Preserves the active [SlipEditorSession] across Activity configuration changes (rotation,
 * font scale, display size, multi-window) and restores only the open slip ID (never raw note text)
 * after process death via [SavedStateHandle].
 */
class TockslipViewModel(
    application: Application,
    private val savedState: SavedStateHandle,
) : AndroidViewModel(application) {
    // Dedicated SupervisorJob scope so an in-flight save finishes cleanly even during onCleared().
    private val sessionScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val repository = VaultRepository(application)

    val session = SlipEditorSession(
        store = repository,
        scope = sessionScope,
        pendingRestoreSlipId = savedState.get<String>(KEY_ACTIVE_SLIP_ID),
        onActiveSlipIdChanged = { id -> savedState[KEY_ACTIVE_SLIP_ID] = id },
        onVaultChanged = { refreshWidgetsAsync() },
    )

    init {
        session.start()
    }

    private val uiPrefs = application.getSharedPreferences(PREFS_UI, Context.MODE_PRIVATE)

    var darkModeOverride by mutableStateOf(
        if (uiPrefs.contains(KEY_DARK_MODE)) uiPrefs.getBoolean(KEY_DARK_MODE, false) else null,
    )
        private set

    var showWordCharStatusBar by mutableStateOf(uiPrefs.getBoolean(KEY_WORD_CHAR_STATUS_BAR, true))
        private set

    var showLineNumbers by mutableStateOf(uiPrefs.getBoolean(KEY_LINE_NUMBERS, true))
        private set

    var hideMarkdownSyntax by mutableStateOf(uiPrefs.getBoolean(KEY_HIDE_MARKDOWN_SYNTAX, false))
        private set

    var pinnedSlipIds by mutableStateOf<Set<String>>(
        uiPrefs.getStringSet(KEY_PINNED_SLIP_IDS, emptySet())?.toSet() ?: emptySet(),
    )
        private set

    fun setDarkModeEnabled(enabled: Boolean) {
        darkModeOverride = enabled
        uiPrefs.edit { putBoolean(KEY_DARK_MODE, enabled) }
        refreshWidgetsAsync()
    }

    fun setWordCharStatusBarVisible(visible: Boolean) {
        showWordCharStatusBar = visible
        uiPrefs.edit { putBoolean(KEY_WORD_CHAR_STATUS_BAR, visible) }
    }

    fun setLineNumbersVisible(visible: Boolean) {
        showLineNumbers = visible
        uiPrefs.edit { putBoolean(KEY_LINE_NUMBERS, visible) }
    }

    fun setHideMarkdownSyntaxEnabled(hidden: Boolean) {
        hideMarkdownSyntax = hidden
        uiPrefs.edit { putBoolean(KEY_HIDE_MARKDOWN_SYNTAX, hidden) }
    }

    fun togglePinSlip(slipId: String) {
        val next = pinnedSlipIds.toMutableSet()
        if (!next.add(slipId)) next.remove(slipId)
        pinnedSlipIds = next
        uiPrefs.edit { putStringSet(KEY_PINNED_SLIP_IDS, next) }
    }

    fun onSafFolderSelected(uri: Uri) {
        session.switchVault { repository.persistSafTreeUriString(uri.toString()) }
            .invokeOnCompletion { refreshWidgetsAsync() }
    }

    private fun refreshWidgetsAsync() {
        sessionScope.launch(Dispatchers.IO) {
            TockslipWidgetContract.updateAllWidgets(getApplication())
        }
    }

    override fun onCleared() {
        val flushJob = session.close()
        flushJob.invokeOnCompletion { sessionScope.cancel() }
        super.onCleared()
    }

    private companion object {
        const val KEY_ACTIVE_SLIP_ID = "active_slip_id"
        const val PREFS_UI = "tockslip_ui_prefs"
        const val KEY_DARK_MODE = "dark_mode_enabled"
        const val KEY_WORD_CHAR_STATUS_BAR = "word_char_status_bar_visible"
        const val KEY_LINE_NUMBERS = "line_numbers_visible"
        const val KEY_HIDE_MARKDOWN_SYNTAX = "hide_markdown_syntax_enabled"
        const val KEY_PINNED_SLIP_IDS = "pinned_slip_ids"
    }
}
