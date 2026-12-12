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

    fun setDarkModeEnabled(enabled: Boolean) {
        darkModeOverride = enabled
        uiPrefs.edit { putBoolean(KEY_DARK_MODE, enabled) }
        refreshWidgetsAsync()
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
    }
}
