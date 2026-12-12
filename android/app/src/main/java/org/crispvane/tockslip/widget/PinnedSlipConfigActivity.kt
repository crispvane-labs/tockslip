// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.glance.appwidget.GlanceAppWidgetManager
import kotlinx.coroutines.launch
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.VaultRepository
import org.crispvane.tockslip.ui.TockslipTheme

/**
 * Lightweight widget configuration picker for [PinnedSlipWidget]. Lets the user select any
 * existing Markdown slip to pin onto their Home Screen or Lock Screen.
 */
class PinnedSlipConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID

        setResult(RESULT_CANCELED)
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val darkOverride = TockslipWidgetContract.readDarkModeOverride(this)
        val repository = VaultRepository(applicationContext)

        setContent {
            val darkTheme = darkOverride ?: isSystemInDarkTheme()
            var slips by remember { mutableStateOf<List<SlipRecord>>(emptyList()) }
            var loaded by remember { mutableStateOf(false) }
            val scope = rememberCoroutineScope()

            LaunchedEffect(Unit) {
                slips = runCatching { repository.listSlips().slips }.getOrDefault(emptyList())
                loaded = true
            }

            TockslipTheme(darkTheme = darkTheme) {
                Surface(
                    color = MaterialTheme.colorScheme.background,
                    modifier = Modifier.fillMaxSize(),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .statusBarsPadding()
                            .padding(16.dp),
                    ) {
                        Text(
                            text = "Select Slip to Pin",
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onBackground,
                        )
                        Spacer(Modifier.height(12.dp))
                        if (loaded && slips.isEmpty()) {
                            Text(
                                text = "No slips found in your active vault yet. Create a note in Tockslip first.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        } else {
                            LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                items(slips, key = { it.id }) { slip ->
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable {
                                                scope.launch {
                                                    PinnedSlipStore.setPinnedSlipId(
                                                        this@PinnedSlipConfigActivity,
                                                        appWidgetId,
                                                        slip.id,
                                                    )
                                                    runCatching {
                                                        val glanceId = GlanceAppWidgetManager(
                                                            this@PinnedSlipConfigActivity,
                                                        ).getGlanceIdBy(appWidgetId)
                                                        PinnedSlipWidget().update(
                                                            this@PinnedSlipConfigActivity,
                                                            glanceId,
                                                        )
                                                    }
                                                    val result = Intent().putExtra(
                                                        AppWidgetManager.EXTRA_APPWIDGET_ID,
                                                        appWidgetId,
                                                    )
                                                    setResult(RESULT_OK, result)
                                                    finish()
                                                }
                                            }
                                            .padding(vertical = 12.dp),
                                    ) {
                                        Text(
                                            text = formatSlipWidgetTitle(slip),
                                            fontFamily = FontFamily.Monospace,
                                            style = MaterialTheme.typography.bodyMedium,
                                            fontWeight = FontWeight.SemiBold,
                                            color = MaterialTheme.colorScheme.onBackground,
                                            maxLines = 1,
                                        )
                                        Text(
                                            text = slip.relativeFilename,
                                            fontFamily = FontFamily.Monospace,
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 1,
                                        )
                                    }
                                    HorizontalDivider()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
