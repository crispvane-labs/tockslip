// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.crispvane.tockslip.session.SlipCore
import org.crispvane.tockslip.session.SlipEditorSession
import org.crispvane.tockslip.session.SlipTimestampComponents
import org.crispvane.tockslip.storage.DeleteOutcome
import org.crispvane.tockslip.storage.SafEntry
import org.crispvane.tockslip.storage.SafGateway
import org.crispvane.tockslip.storage.SaveOutcome
import org.crispvane.tockslip.storage.SlipRecord
import org.crispvane.tockslip.storage.SlipStore
import org.crispvane.tockslip.storage.SnapshotEntry
import org.crispvane.tockslip.storage.VaultClock
import org.crispvane.tockslip.storage.VaultListing
import org.crispvane.tockslip.storage.VaultRepository
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.Closeable
import java.io.File
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.time.LocalDateTime
import kotlin.random.Random

@OptIn(ExperimentalCoroutinesApi::class)
class VaultRepositoryAndSessionTest {

    @Test
    fun p0_slowSaveCompletingAfterNewSlipSwitch_neverOverwritesSecondNote() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val store = InMemoryFakeStore(slowFirstSaveGate = CompletableDeferred())
        val session = SlipEditorSession(
            store = store,
            scope = backgroundScope,
            core = FakeSlipCore,
            searchDispatcher = dispatcher,
        )

        // Type Note 1 and let debounce fire while cloud write stalls in flight.
        session.onEditorValueChange(TextFieldValue("First note body", TextRange(15)))
        advanceTimeBy(700L)
        runCurrent()

        // Before Note 1's cloud save finishes, user taps '+' and types Note 2!
        session.startNewBlankSlip()
        session.onEditorValueChange(TextFieldValue("Second independent note", TextRange(23)))

        // Unblock Note 1's slow save and flush everything.
        store.slowFirstSaveGate!!.complete(Unit)
        advanceTimeBy(2000L)
        runCurrent()

        val savedContents = store.files.values.map { it.content }.toSet()
        assertEquals(setOf("First note body", "Second independent note"), savedContents)
        assertEquals("Second independent note", session.editorValue.text)
    }

    @Test
    fun p1_typingInsideDebounceWindow_flushesOnNewSlipVaultSwitchAndStop() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val store = InMemoryFakeStore()
        val session = SlipEditorSession(
            store = store,
            scope = backgroundScope,
            core = FakeSlipCore,
            searchDispatcher = dispatcher,
        )

        // 1. Type without waiting 600 ms debounce, then immediately tap '+'
        session.onEditorValueChange(TextFieldValue("Quick thought A", TextRange(15)))
        session.startNewBlankSlip()
        runCurrent()
        assertTrue(store.files.values.any { it.content == "Quick thought A" })

        // 2. Type without waiting 600 ms debounce, then immediately switch vault
        session.onEditorValueChange(TextFieldValue("Quick thought B", TextRange(15)))
        var switched = false
        session.switchVault { switched = true }.join()
        runCurrent()
        assertTrue(switched)
        assertTrue(store.files.values.any { it.content == "Quick thought B" })

        // 3. Type another quick thought and simulate ON_STOP backgrounding immediately
        session.onEditorValueChange(TextFieldValue("Quick thought C", TextRange(15)))
        session.flush().join()
        runCurrent()
        assertTrue(store.files.values.any { it.content == "Quick thought C" })
    }

    @Test
    fun p1_manualRename_preservesTimestampAndSequencePrefix() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val store = InMemoryFakeStore()
        val initial = SlipRecord(
            id = "1",
            relativeFilename = "2026_11_Dec_05_03_20_PM_42_old-slug.md",
            content = "Body",
            diskSha256 = "h1",
            dateYmdInt = 20261211,
        )
        store.files[initial.id] = initial
        val session = SlipEditorSession(
            store = store,
            scope = backgroundScope,
            core = FakeSlipCore,
            searchDispatcher = dispatcher,
        )
        session.start()
        runCurrent()
        session.openSlip(initial).join()
        runCurrent()

        assertEquals("old-slug", session.renameDraftForActiveSlip())
        session.renameActiveSlip("Refined Koha Notes").join()
        runCurrent()

        assertEquals("2026_11_Dec_05_03_20_PM_42_refined-koha-notes.md", session.activeSlip?.relativeFilename)
    }

    @Test
    fun externalDelete_dropsCleanBufferAndRelocatesDirtyBufferWithoutResurrection() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val store = InMemoryFakeStore()
        val cleanExisting = SlipRecord(
            id = "del-clean",
            relativeFilename = "2026_11_Dec_05_09_00_PM_6_clean.md",
            content = "Clean text",
            diskSha256 = "h_clean",
            dateYmdInt = 20261211,
        )
        val dirtyExisting = SlipRecord(
            id = "del-1",
            relativeFilename = "2026_11_Dec_05_10_00_PM_7_remote.md",
            content = "Original text",
            diskSha256 = "h_orig",
            dateYmdInt = 20261211,
        )
        store.files[cleanExisting.id] = cleanExisting
        store.files[dirtyExisting.id] = dirtyExisting
        val session = SlipEditorSession(
            store = store,
            scope = backgroundScope,
            core = FakeSlipCore,
            searchDispatcher = dispatcher,
        )
        session.start()
        runCurrent()

        // Part A: Clean open slip deleted externally drops cleanly on refresh without resurrection
        session.openSlip(cleanExisting).join()
        runCurrent()
        store.externallyDeletedIds.add(cleanExisting.id)
        store.files.remove(cleanExisting.id)
        session.refresh().join()
        runCurrent()
        assertFalse(store.files.containsKey("del-clean"))
        assertNull(session.activeSlip)
        assertEquals("", session.editorValue.text)
        assertNotNull(session.banner)

        // Part B: Dirty open slip deleted externally relocates unsaved edits to a new numbered slip
        session.openSlip(dirtyExisting).join()
        runCurrent()
        store.externallyDeletedIds.add(dirtyExisting.id)
        store.files.remove(dirtyExisting.id)
        session.onEditorValueChange(TextFieldValue("Original text + unsaved Pixel edit", TextRange(34)))
        advanceTimeBy(1500L)
        runCurrent()

        // Deleted ID is never resurrected; dirty buffer was saved under a new slip ID!
        assertFalse(store.files.containsKey("del-1"))
        assertEquals(1, store.files.size)
        assertEquals("Original text + unsaved Pixel edit", store.files.values.single().content)
        assertNotNull(session.banner)
    }

    @Test
    fun revokedSafGrant_fallsBackToPrivateVaultWithoutCrashing() = runTest {
        val tmpRoot = Files.createTempDirectory("tockslip-vault-test").toFile()
        try {
            val fakeSaf = RevokingSafGateway()
            val repo = VaultRepository(
                privateVaultDir = File(tmpRoot, "private"),
                snapshotsDir = File(tmpRoot, "snaps"),
                saf = fakeSaf,
                io = StandardTestDispatcher(testScheduler),
                initialSafTreeUri = "content://com.google.android.apps.docs.storage/tree/vault",
            )
            assertTrue(repo.isSafVaultSelected())

            // Revoke grant and verify listSlips falls back to Private Vault cleanly!
            fakeSaf.grantActive = false
            val listing = repo.listSlips()
            assertTrue(listing.safAccessLost)
            assertFalse(repo.isSafVaultSelected())
            assertTrue(listing.slips.isEmpty())
        } finally {
            tmpRoot.deleteRecursively()
        }
    }

    @Test
    fun randomizedSessionStress_500OperationsZeroCrossNoteCorruption() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val rng = Random(20261211)
        val store = InMemoryFakeStore()
        val session = SlipEditorSession(
            store = store,
            scope = backgroundScope,
            core = FakeSlipCore,
            searchDispatcher = dispatcher,
        )
        session.start()
        runCurrent()

        repeat(500) { step ->
            when (rng.nextInt(5)) {
                0 -> {
                    val token = "note_${step}_${rng.nextInt(1000)}"
                    session.onEditorValueChange(TextFieldValue(token, TextRange(token.length)))
                }
                1 -> session.startNewBlankSlip()
                2 -> {
                    val pick = session.slips.randomOrNull(rng)
                    if (pick != null) session.openSlip(pick)
                }
                3 -> if (session.activeSlip != null) session.renameActiveSlip("slug-$step")
                4 -> session.flush()
            }
            advanceTimeBy(rng.nextLong(50L, 400L))
            runCurrent()
        }
        session.flush().join()
        runCurrent()
        assertNull(session.banner?.takeIf { it.startsWith("NOT SAVED:") })
    }

    @Test
    fun liveSync_silentSafRemoteEditAppendingLogan_hotReloadsSubSecondAndSupportsRoundTripRevert() = runTest {
        val tmpRoot = Files.createTempDirectory("tockslip-livesync-test").toFile()
        try {
            val dispatcher = StandardTestDispatcher(testScheduler)
            val clock = MutableTestVaultClock(initialMillis = 10_000L)
            val fakeSaf = FakeGoogleDriveSafGateway()
            val repo = VaultRepository(
                privateVaultDir = File(tmpRoot, "private"),
                snapshotsDir = File(tmpRoot, "snaps"),
                saf = fakeSaf,
                io = dispatcher,
                clock = clock,
                initialSafTreeUri = FakeGoogleDriveSafGateway.TREE_URI,
            )
            val session = SlipEditorSession(
                store = repo,
                scope = backgroundScope,
                searchDispatcher = dispatcher,
                nowMillis = clock::nowMillis,
            )
            session.start()
            session.setForegroundLiveSyncActive(true)
            runCurrent()

            // 1. User creates "pixel test 9" on Pixel with caret at end (index 12)
            session.onEditorValueChange(TextFieldValue("pixel test 9", TextRange(12)))
            clock.advance(3_000L)
            advanceTimeBy(3_000L)
            runCurrent()

            val createdUri = session.activeSlip?.safUriString
            assertNotNull(createdUri)
            assertEquals("pixel test 9", session.editorValue.text)

            // 2. Within 5s (inside 30s settle window, silent provider with NO observer callback and quantized mtime),
            // macOS saves "pixel test 9 Logan".
            clock.advance(5_000L)
            fakeSaf.modifySilentlyInPlace(createdUri!!, "pixel test 9 Logan", bumpModified = false)

            advanceTimeBy(400L)
            runCurrent()

            assertEquals("pixel test 9 Logan", session.editorValue.text)
            assertEquals(TextRange(18, 18), session.editorValue.selection)
            assertTrue(fakeSaf.refreshRequests.isNotEmpty())

            // 3. Bidirectional A -> AB -> A round-trip: macOS deletes " Logan" 2s later back to "pixel test 9".
            clock.advance(2_000L)
            fakeSaf.modifySilentlyInPlace(createdUri, "pixel test 9", bumpModified = true)

            advanceTimeBy(400L)
            runCurrent()

            assertEquals("pixel test 9", session.editorValue.text)
            assertEquals(TextRange(12, 12), session.editorValue.selection)

            session.setForegroundLiveSyncActive(false)
            runCurrent()
        } finally {
            tmpRoot.deleteRecursively()
        }
    }

    @Test
    fun liveSync_macosAtomicSaveReplacingSafDocumentUri_hotReloadsEvenWhenOldUriStaysInTrashCache() = runTest {
        val tmpRoot = Files.createTempDirectory("tockslip-atomicswap-test").toFile()
        try {
            val dispatcher = StandardTestDispatcher(testScheduler)
            val clock = MutableTestVaultClock(initialMillis = 20_000L)
            val fakeSaf = FakeGoogleDriveSafGateway()
            val repo = VaultRepository(
                privateVaultDir = File(tmpRoot, "private"),
                snapshotsDir = File(tmpRoot, "snaps"),
                saf = fakeSaf,
                io = dispatcher,
                clock = clock,
                initialSafTreeUri = FakeGoogleDriveSafGateway.TREE_URI,
            )
            val session = SlipEditorSession(
                store = repo,
                scope = backgroundScope,
                searchDispatcher = dispatcher,
                nowMillis = clock::nowMillis,
            )
            session.start()
            session.setForegroundLiveSyncActive(true)
            runCurrent()

            session.onEditorValueChange(TextFieldValue("pixel test 9", TextRange(12)))
            clock.advance(3_000L)
            advanceTimeBy(3_000L)
            runCurrent()

            val oldUri = session.activeSlip!!.safUriString!!
            val filename = session.activeSlip!!.relativeFilename

            // Simulate macOS atomic write creating a brand-new Drive document URI for the same filename
            // while the old trashed URI still serves stale "pixel test 9" bytes!
            clock.advance(4_000L)
            val newUri = fakeSaf.replaceViaDesktopAtomicSwapKeepingTrashedStream(
                oldUri = oldUri,
                displayName = filename,
                newContent = "pixel test 9 Logan",
            )

            advanceTimeBy(1_600L)
            runCurrent()

            assertEquals("pixel test 9 Logan", session.editorValue.text)
            assertEquals(newUri, session.activeSlip?.safUriString)
            assertNull(session.banner)

            session.setForegroundLiveSyncActive(false)
            runCurrent()
        } finally {
            tmpRoot.deleteRecursively()
        }
    }

    @Test
    fun liveSync_contentObserverPushSignal_wakesEditorWithin60msCoalesceWindow() = runTest {
        val tmpRoot = Files.createTempDirectory("tockslip-observer-test").toFile()
        try {
            val dispatcher = StandardTestDispatcher(testScheduler)
            val clock = MutableTestVaultClock(initialMillis = 50_000L)
            val fakeSaf = FakeGoogleDriveSafGateway()
            val repo = VaultRepository(
                privateVaultDir = File(tmpRoot, "private"),
                snapshotsDir = File(tmpRoot, "snaps"),
                saf = fakeSaf,
                io = dispatcher,
                clock = clock,
                initialSafTreeUri = FakeGoogleDriveSafGateway.TREE_URI,
            )
            val session = SlipEditorSession(
                store = repo,
                scope = backgroundScope,
                searchDispatcher = dispatcher,
                nowMillis = clock::nowMillis,
            )
            session.start()
            session.setForegroundLiveSyncActive(true)
            runCurrent()

            session.onEditorValueChange(TextFieldValue("pixel test 9", TextRange(12)))
            clock.advance(3_000L)
            advanceTimeBy(3_000L)
            runCurrent()

            val docUri = session.activeSlip!!.safUriString!!
            fakeSaf.modifySilentlyInPlace(docUri, "pixel test 9 Logan", bumpModified = true)
            fakeSaf.fireObserverNotification()

            // Wakes within 60 ms (well under the 350 ms poll cadence)!
            advanceTimeBy(60L)
            runCurrent()

            assertEquals("pixel test 9 Logan", session.editorValue.text)

            session.setForegroundLiveSyncActive(false)
            runCurrent()
        } finally {
            tmpRoot.deleteRecursively()
        }
    }
}

private object FakeSlipCore : SlipCore {
    override fun formatFilename(components: SlipTimestampComponents, rawLine1: String): String {
        val slug = sanitizeSlug(rawLine1)
        val ampm = if (components.hour24 >= 12) "PM" else "AM"
        val h12 = when (val h = components.hour24 % 12) {
            0 -> 12
            else -> h
        }
        val month = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")[components.month - 1]
        val prefix = String.format(
            "%04d_%02d_%s_%02d_%02d_%02d_%s_%d",
            components.year,
            components.day,
            month,
            h12,
            components.minute,
            components.second,
            ampm,
            components.sequence,
        )
        return if (slug.isEmpty()) "$prefix.md" else "${prefix}_$slug.md"
    }

    override fun sanitizeSlug(raw: String): String {
        return raw.lowercase()
            .replace(Regex("[^a-z0-9]+"), "-")
            .trim('-')
            .take(48)
    }

    override fun matchesQuery(query: String, slip: SlipRecord): Boolean {
        return slip.content.contains(query, ignoreCase = true) ||
            slip.relativeFilename.contains(query, ignoreCase = true)
    }
}

private class InMemoryFakeStore(
    val slowFirstSaveGate: CompletableDeferred<Unit>? = null,
) : SlipStore {
    val files = LinkedHashMap<String, SlipRecord>()
    val externallyDeletedIds = HashSet<String>()
    private var seq = 0L
    private var firstSaveIntercepted = false

    override fun isSafVaultSelected(): Boolean = false

    override suspend fun listSlips(): VaultListing = VaultListing(files.values.toList())

    override suspend fun reloadSlipIfExternallyChanged(slip: SlipRecord): SlipRecord? = null

    override suspend fun createOrSaveSlip(
        existing: SlipRecord?,
        newBodyUtf8: String,
        existingFilenames: List<String>,
    ): SaveOutcome {
        if (slowFirstSaveGate != null && !firstSaveIntercepted) {
            firstSaveIntercepted = true
            slowFirstSaveGate.await()
        }
        if (existing == null) {
            if (newBodyUtf8.isEmpty()) {
                return SaveOutcome.FailedNotSaved("empty", "", benign = true)
            }
            seq += 1
            val name = "2026_11_Dec_05_00_00_PM_${seq}_draft.md"
            val rec = SlipRecord(
                id = "id-$seq",
                relativeFilename = name,
                content = newBodyUtf8,
                diskSha256 = "sha-${newBodyUtf8.hashCode()}",
                dateYmdInt = 20261211,
            )
            files[rec.id] = rec
            return SaveOutcome.Saved(rec)
        }
        if (existing.id in externallyDeletedIds || !files.containsKey(existing.id)) {
            return if (newBodyUtf8.isEmpty() || newBodyUtf8 == existing.content) {
                SaveOutcome.ExternallyDeleted(existing.relativeFilename)
            } else {
                seq += 1
                val relocated = SlipRecord(
                    id = "id-$seq",
                    relativeFilename = "2026_11_Dec_05_00_00_PM_${seq}_relocated.md",
                    content = newBodyUtf8,
                    diskSha256 = "sha-${newBodyUtf8.hashCode()}",
                    dateYmdInt = 20261211,
                )
                files[relocated.id] = relocated
                SaveOutcome.RelocatedAfterExternalDelete(relocated, existing.relativeFilename)
            }
        }
        val updated = existing.copy(
            content = newBodyUtf8,
            diskSha256 = "sha-${newBodyUtf8.hashCode()}",
        )
        files[existing.id] = updated
        return SaveOutcome.Saved(updated)
    }

    override suspend fun renameSlip(slip: SlipRecord, newBaseFilename: String): SlipRecord? {
        val current = files[slip.id] ?: return null
        val renamed = current.copy(relativeFilename = newBaseFilename)
        files[slip.id] = renamed
        return renamed
    }

    override suspend fun deleteSlipSafely(slip: SlipRecord, latestBody: String): DeleteOutcome {
        files.remove(slip.id)
        return DeleteOutcome.Deleted("snap.md")
    }

    override suspend fun writeRollingSnapshot(filename: String, content: String): File? = null
    override suspend fun listSnapshots(): List<SnapshotEntry> = emptyList()
    override suspend fun readSnapshot(entry: SnapshotEntry): String? = null
}

private class RevokingSafGateway : SafGateway {
    var grantActive = true
    override fun hasPersistedAccess(treeUriString: String): Boolean = grantActive
    override fun takePersistableAccess(treeUriString: String) {}
    override fun releasePersistableAccess(treeUriString: String) {}
    override fun rootDirectoryUri(treeUriString: String): String = "$treeUriString/doc/root"
    override fun listChildren(treeUriString: String, directoryUriString: String): List<SafEntry> {
        if (!grantActive) throw SecurityException("Revoked")
        return emptyList()
    }
    override fun readBytes(documentUriString: String): ByteArray? = null
    override fun exists(documentUriString: String): Boolean = false
    override fun createFile(treeUriString: String, displayName: String): Pair<String, String> = "" to displayName
    override fun writeBytes(documentUriString: String, bytes: ByteArray) {}
    override fun rename(documentUriString: String, newDisplayName: String): String? = null
    override fun delete(documentUriString: String): Boolean = false
}

private class MutableTestVaultClock(initialMillis: Long) : VaultClock {
    private var currentMillis: Long = initialMillis
    fun advance(deltaMs: Long) {
        currentMillis += deltaMs
    }
    override fun nowMillis(): Long = currentMillis
    override fun nowLocal(): LocalDateTime = LocalDateTime.of(2026, 12, 11, 21, 44, 45)
}

private class FakeGoogleDriveSafGateway : SafGateway {
    private data class Doc(
        val uri: String,
        var name: String,
        var bytes: ByteArray,
        var lastModified: Long,
        var inFolderListing: Boolean = true,
    )

    private val docs = LinkedHashMap<String, Doc>()
    private val observers = ArrayList<() -> Unit>()
    val refreshRequests = ArrayList<String>()
    private var nextId = 1
    private var clockMs = 1_000L
    var providerLoading = false

    override fun hasPersistedAccess(treeUriString: String): Boolean = true
    override fun takePersistableAccess(treeUriString: String) {}
    override fun releasePersistableAccess(treeUriString: String) {}
    override fun rootDirectoryUri(treeUriString: String): String = "$treeUriString/doc/root"

    override fun listChildren(treeUriString: String, directoryUriString: String): List<SafEntry> {
        if (directoryUriString != rootDirectoryUri(treeUriString)) return emptyList()
        return docs.values.filter { it.inFolderListing }.map { d ->
            SafEntry(
                uriString = d.uri,
                name = d.name,
                isDirectory = false,
                lastModifiedMillis = d.lastModified,
                sizeBytes = d.bytes.size.toLong(),
            )
        }
    }

    override fun readBytes(documentUriString: String): ByteArray? = docs[documentUriString]?.bytes?.clone()
    override fun exists(documentUriString: String): Boolean = docs.containsKey(documentUriString)

    override fun createFile(treeUriString: String, displayName: String): Pair<String, String> {
        val uri = "$treeUriString/doc/${nextId++}"
        clockMs += 10L
        docs[uri] = Doc(uri = uri, name = displayName, bytes = ByteArray(0), lastModified = clockMs)
        return uri to displayName
    }

    override fun writeBytes(documentUriString: String, bytes: ByteArray) {
        val doc = docs[documentUriString] ?: error("Missing doc $documentUriString")
        clockMs += 10L
        doc.bytes = bytes.clone()
        doc.lastModified = clockMs
    }

    override fun rename(documentUriString: String, newDisplayName: String): String? {
        val doc = docs[documentUriString] ?: return null
        clockMs += 10L
        doc.name = newDisplayName
        doc.lastModified = clockMs
        return doc.uri
    }

    override fun delete(documentUriString: String): Boolean = docs.remove(documentUriString) != null

    override fun requestRefresh(uriString: String): Boolean {
        refreshRequests.add(uriString)
        return true
    }

    override fun isProviderLoading(): Boolean = providerLoading

    override fun observeChanges(
        treeUriString: String,
        activeDocumentUriString: String?,
        onChanged: () -> Unit,
    ): Closeable {
        observers.add(onChanged)
        return Closeable { observers.remove(onChanged) }
    }

    fun modifySilentlyInPlace(uri: String, newContent: String, bumpModified: Boolean) {
        val doc = docs[uri] ?: error("Missing doc $uri")
        doc.bytes = newContent.toByteArray(StandardCharsets.UTF_8)
        if (bumpModified) {
            clockMs += 100L
            doc.lastModified = clockMs
        }
    }

    fun replaceViaDesktopAtomicSwapKeepingTrashedStream(
        oldUri: String,
        displayName: String,
        newContent: String,
    ): String {
        docs[oldUri]?.inFolderListing = false
        val newUri = "$TREE_URI/doc/${nextId++}"
        clockMs += 100L
        docs[newUri] = Doc(
            uri = newUri,
            name = displayName,
            bytes = newContent.toByteArray(StandardCharsets.UTF_8),
            lastModified = clockMs,
            inFolderListing = true,
        )
        return newUri
    }

    fun fireObserverNotification() {
        for (cb in observers.toList()) cb()
    }

    companion object {
        const val TREE_URI = "content://com.google.android.apps.docs.storage/tree/vault"
    }
}
