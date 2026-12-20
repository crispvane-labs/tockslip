// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.SnapshotEntry
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class HelpOperatorEntry(
    val category: String,
    val syntax: String,
    val behavior: String,
    val example: String,
)

val TockslipOfflineHelpCatalog: List<HelpOperatorEntry> = listOf(
    HelpOperatorEntry("Core Boolean", "term1 term2 / AND", "Matches notes containing all terms", "koha z3950"),
    HelpOperatorEntry("Core Boolean", "term1 OR term2 (|)", "Matches notes containing either term", "koha OR alma"),
    HelpOperatorEntry("Core Boolean", "-term / -\"phrase\"", "Excludes matching notes", "cataloguing -draft"),
    HelpOperatorEntry("Core Boolean", "\"exact phrase\"", "Exact contiguous phrase match", "\"marc 21 record\""),
    HelpOperatorEntry("Core Boolean", "( ... )", "Parenthetical boolean precedence", "(koha OR folio) -archive"),
    HelpOperatorEntry("Wildcard", "prefix*", "Prefix truncation match", "librar*"),
    HelpOperatorEntry("Tagged Notes", "has:tag", "All notes with at least one tag", "has:tag after:2026-12-01"),
    HelpOperatorEntry("Untagged Notes", "-has:tag / is:untagged", "All notes with zero tags", "-has:tag"),
    HelpOperatorEntry("Specific Tag", "tag:<name> / #<name>", "Matches tag token (supports tag:prefix*)", "tag:library/*"),
    HelpOperatorEntry("Exclude Tag", "-tag:<name> / -#<name>", "Excludes notes with tag token", "has:tag -tag:archive"),
    HelpOperatorEntry("Header / Title", "intitle:<term>", "Matches ATX headers or Line 1 / slug", "intitle:\"weekly review\""),
    HelpOperatorEntry("Filename", "filename:<term>", "Matches .md filename or subfolder", "filename:2026_11_Dec"),
    HelpOperatorEntry("Date Range", "after: / before:", "Filters by YYYY-MM-DD slip date", "after:2026-01-01 before:2026-12-31"),
)

@Composable
fun MasterSearchSheetContent(
    query: String,
    onQueryChange: (String) -> Unit,
    slips: List<SlipRecord>,
    pinnedSlipIds: Set<String> = emptySet(),
    onTogglePinSlip: (String) -> Unit = {},
    onSelectSlip: (SlipRecord) -> Unit,
) {
    var showPinnedOnly by remember { mutableStateOf(false) }
    val displayedSlips = remember(slips, pinnedSlipIds, showPinnedOnly) {
        if (showPinnedOnly) slips.filter { it.id in pinnedSlipIds } else slips
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "Master Search (Offline • Zero History)",
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
            )
            Button(
                onClick = { showPinnedOnly = !showPinnedOnly },
                shape = RoundedCornerShape(8.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.onBackground,
                    contentColor = MaterialTheme.colorScheme.background,
                ),
            ) {
                Text(if (showPinnedOnly) "✓ Pinned" else "Pinned")
            }
        }
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = query,
            onValueChange = onQueryChange,
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
        )
        Spacer(Modifier.height(12.dp))
        LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            items(displayedSlips, key = { it.id }) { slip ->
                val isPinned = slip.id in pinnedSlipIds
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onSelectSlip(slip) }
                        .padding(vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = if (isPinned) "✓ ${slip.relativeFilename}" else slip.relativeFilename,
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.SemiBold,
                        )
                        val preview = slip.content.lineSequence().firstOrNull().orEmpty().take(90)
                        if (preview.isNotBlank()) {
                            Text(
                                text = preview,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                            )
                        }
                    }
                    TextButton(onClick = { onTogglePinSlip(slip.id) }) {
                        Text(if (isPinned) "Unpin" else "Pin")
                    }
                }
                HorizontalDivider()
            }
        }
    }
}

@Composable
fun TagsIndexSheetContent(
    tagsMarkdown: String,
    statusMessage: String?,
    onSaveTagsClick: () -> Unit,
) {
    val scroll = rememberScrollState()
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "Tags (Read-Only)",
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
            )
            Button(
                onClick = onSaveTagsClick,
                shape = RoundedCornerShape(8.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.onBackground,
                    contentColor = MaterialTheme.colorScheme.background,
                ),
            ) {
                Text("Save")
            }
        }
        if (!statusMessage.isNullOrBlank()) {
            Text(
                text = statusMessage,
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.labelSmall,
            )
        }
        HorizontalDivider()
        Text(
            text = tagsMarkdown,
            fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(scroll)
                .padding(bottom = 24.dp),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OfflineHelpSheetContent() {
    var selectedTab by remember { mutableIntStateOf(0) }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp),
    ) {
        PrimaryTabRow(selectedTabIndex = selectedTab) {
            Tab(
                selected = selectedTab == 0,
                onClick = { selectedTab = 0 },
                text = { Text("Search Operators") },
            )
            Tab(
                selected = selectedTab == 1,
                onClick = { selectedTab = 1 },
                text = { Text("Privacy & Air-Gap") },
            )
        }
        Spacer(Modifier.height(12.dp))
        if (selectedTab == 0) {
            Text(
                text = "Zero network permissions. Plain UTF-8 Markdown only. No space after ':' or '-'.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(10.dp))
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(TockslipOfflineHelpCatalog) { entry ->
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(
                                text = entry.syntax,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.bodyMedium,
                            )
                            Text(
                                text = entry.category,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
                        Text(text = entry.behavior, style = MaterialTheme.typography.bodySmall)
                        Text(
                            text = "Example: ${entry.example}",
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(4.dp))
                        HorizontalDivider()
                    }
                }
            }
        } else {
            OfflinePrivacyPolicyContent()
        }
    }
}

@Composable
private fun OfflinePrivacyPolicyContent() {
    val scroll = rememberScrollState()
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(scroll)
            .padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = "Privacy Policy & Air-Gap Guarantee",
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
        )
        Text(
            text = "Version: 0.5.5 • Effective Date: 2026-12-20 • Publisher: Crispvane Labs • License: Apache-2.0",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(
            text = "1. Zero-PII OS-Enforced Air-Gap: Tockslip declares zero Android network permissions (no INTERNET, no ACCESS_NETWORK_STATE) and zero All Files Access (no MANAGE_EXTERNAL_STORAGE). No personal data, note contents, search queries, analytics, crash telemetry, or advertising identifiers are ever collected, logged, sold, or transmitted.",
            style = MaterialTheme.typography.bodySmall,
        )
        Text(
            text = "2. Local-Only Storage: Notes remain strictly on your device inside Tockslip's private vault or the external folder you explicitly select via the Android Storage Access Framework (SAF). Rolling 5-minute recovery snapshots stay in no-backup local storage and can be removed at any time by clearing app storage or uninstalling.",
            style = MaterialTheme.typography.bodySmall,
        )
        Text(
            text = "3. Automated Decision-Making & AI Transparency (Australia Privacy Act APP 1.7–1.9 & EU AI Act Art. 50): Tockslip collects no personal information, performs no automated decision-making on personal data, embeds no generative AI systems, and produces no synthetic media.",
            style = MaterialTheme.typography.bodySmall,
        )
        Text(
            text = "4. Statutory Consumer Guarantees (Australian Consumer Law & International Rights): Because no remote user account or server data exists, there is no remote record to access, port, or erase. Nothing limits any non-excludable statutory guarantee under the Competition and Consumer Act 2010 (Cth) or applicable local law.",
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

@Composable
fun SnapshotRecoverySheetContent(
    snapshots: List<SnapshotEntry>,
    onRestoreSnapshot: (SnapshotEntry) -> Unit,
) {
    val formatter = remember { SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US) }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 12.dp),
    ) {
        Text(
            text = "Local Recovery Snapshots (5-Min Rolling)",
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = "Stored strictly on-device in no-backup app storage. Tap a snapshot to restore its plain text as a new slip.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(12.dp))
        if (snapshots.isEmpty()) {
            Text(
                text = "No recovery snapshots yet. Snapshots are recorded every 5 minutes and before safe deletions.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(vertical = 16.dp),
            )
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                items(snapshots, key = { it.filename }) { entry ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onRestoreSnapshot(entry) }
                            .padding(vertical = 10.dp),
                    ) {
                        Text(
                            text = entry.filename,
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Text(
                            text = "${formatter.format(Date(entry.lastModifiedMillis))} • ${entry.sizeBytes} bytes",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}
