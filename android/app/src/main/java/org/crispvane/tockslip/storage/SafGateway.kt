// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

package org.crispvane.tockslip.storage

import android.content.Context
import android.content.Intent
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import androidx.core.net.toUri
import java.io.Closeable
import java.io.FileNotFoundException
import java.util.concurrent.CopyOnWriteArraySet

/** One child entry returned from a single Storage Access Framework directory cursor query. */
data class SafEntry(
    val uriString: String,
    val name: String,
    val isDirectory: Boolean,
    val lastModifiedMillis: Long,
    val sizeBytes: Long,
)

/**
 * Narrow seam around all Storage Access Framework (SAF) operations.
 *
 * Representing URIs as [String] across this boundary allows pure JVM unit & stress tests to replay
 * cloud-provider behaviors (stale read caches, 0-byte settle streams, slow `createFile`, revoked
 * grants, and external deletes) deterministically without requiring Android framework mocks.
 */
interface SafGateway {
    fun hasPersistedAccess(treeUriString: String): Boolean

    fun takePersistableAccess(treeUriString: String)

    fun releasePersistableAccess(treeUriString: String)

    fun rootDirectoryUri(treeUriString: String): String

    /** Lists a directory in a single ContentResolver cursor query. */
    fun listChildren(treeUriString: String, directoryUriString: String): List<SafEntry>

    /** Returns document bytes, or `null` when the document is unreadable or no longer exists. */
    fun readBytes(documentUriString: String): ByteArray?

    fun exists(documentUriString: String): Boolean

    /** Creates a Markdown file in the tree root; returns `(documentUriString, finalDisplayName)`. */
    fun createFile(treeUriString: String, displayName: String): Pair<String, String>

    /** Truncating write of the entire document. */
    fun writeBytes(documentUriString: String, bytes: ByteArray)

    fun rename(documentUriString: String, newDisplayName: String): String?

    fun delete(documentUriString: String): Boolean

    /**
     * Requests the SAF provider to drop stale metadata/stream caches and pull fresh state via
     * [android.content.ContentResolver.refresh].
     */
    fun requestRefresh(uriString: String): Boolean = false

    /**
     * True when the most recent [listChildren] cursor reported [DocumentsContract.EXTRA_LOADING],
     * signaling an in-progress background sync by a cloud [android.provider.DocumentsProvider].
     */
    fun isProviderLoading(): Boolean = false

    /**
     * Registers push [ContentObserver] listeners on the SAF tree, children cursor notification URIs,
     * and optional [activeDocumentUriString].
     */
    fun observeChanges(
        treeUriString: String,
        activeDocumentUriString: String?,
        onChanged: () -> Unit,
    ): Closeable = Closeable {}
}

/** Production [SafGateway] backed by [android.content.ContentResolver] and [DocumentsContract]. */
class AndroidSafGateway(context: Context) : SafGateway {
    private val resolver = context.applicationContext.contentResolver
    @Volatile
    private var lastCursorLoading: Boolean = false
    private val observedCursorNotificationUris = CopyOnWriteArraySet<String>()

    override fun hasPersistedAccess(treeUriString: String): Boolean {
        val target = runCatching { treeUriString.toUri() }.getOrNull() ?: return false
        return resolver.persistedUriPermissions.any {
            it.uri == target && it.isReadPermission && it.isWritePermission
        }
    }

    override fun takePersistableAccess(treeUriString: String) {
        resolver.takePersistableUriPermission(treeUriString.toUri(), RW_FLAGS)
    }

    override fun releasePersistableAccess(treeUriString: String) {
        observedCursorNotificationUris.clear()
        lastCursorLoading = false
        resolver.releasePersistableUriPermission(treeUriString.toUri(), RW_FLAGS)
    }

    override fun rootDirectoryUri(treeUriString: String): String {
        val treeUri = treeUriString.toUri()
        return DocumentsContract.buildDocumentUriUsingTree(
            treeUri,
            DocumentsContract.getTreeDocumentId(treeUri),
        ).toString()
    }

    override fun listChildren(treeUriString: String, directoryUriString: String): List<SafEntry> {
        val treeUri = treeUriString.toUri()
        val dirUri = directoryUriString.toUri()
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri,
            DocumentsContract.getDocumentId(dirUri),
        )
        val cursor = resolver.query(childrenUri, CHILD_PROJECTION, null, null, null)
            ?: throw FileNotFoundException("SAF provider returned no cursor for selected folder")
        val entries = ArrayList<SafEntry>()
        cursor.use { c ->
            lastCursorLoading = runCatching {
                c.extras?.getBoolean(DocumentsContract.EXTRA_LOADING, false) ?: false
            }.getOrDefault(false)
            val notifUri = runCatching { c.notificationUri?.toString() }.getOrNull()
            if (!notifUri.isNullOrBlank()) {
                if (observedCursorNotificationUris.size >= MAX_CURSOR_NOTIFICATION_URIS) {
                    observedCursorNotificationUris.clear()
                }
                observedCursorNotificationUris.add(notifUri)
            }
            while (c.moveToNext()) {
                val docId = c.getString(0) ?: continue
                val name = c.getString(1) ?: continue
                val mime = c.getString(2).orEmpty()
                val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId).toString()
                entries.add(
                    SafEntry(
                        uriString = docUri,
                        name = name,
                        isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR,
                        lastModifiedMillis = if (c.isNull(3)) 0L else c.getLong(3),
                        sizeBytes = if (c.isNull(4)) -1L else c.getLong(4),
                    ),
                )
            }
        }
        return entries
    }

    override fun readBytes(documentUriString: String): ByteArray? {
        return try {
            resolver.openInputStream(documentUriString.toUri())?.use { it.readBytes() }
        } catch (_: FileNotFoundException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    override fun exists(documentUriString: String): Boolean {
        return try {
            resolver.query(
                documentUriString.toUri(),
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                null,
                null,
                null,
            )?.use { it.count > 0 } ?: false
        } catch (_: Exception) {
            false
        }
    }

    override fun createFile(treeUriString: String, displayName: String): Pair<String, String> {
        val rootUri = rootDirectoryUri(treeUriString).toUri()
        val created = DocumentsContract.createDocument(
            resolver,
            rootUri,
            MARKDOWN_MIME,
            displayName,
        ) ?: throw FileNotFoundException("Could not create $displayName in selected SAF folder")
        val resolvedName = runCatching {
            resolver.query(
                created,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
        }.getOrNull()
        return created.toString() to (resolvedName ?: displayName)
    }

    override fun writeBytes(documentUriString: String, bytes: ByteArray) {
        val stream = resolver.openOutputStream(documentUriString.toUri(), "wt")
            ?: throw FileNotFoundException("Could not open SAF document output stream")
        stream.use { it.write(bytes) }
    }

    override fun rename(documentUriString: String, newDisplayName: String): String? {
        return DocumentsContract.renameDocument(
            resolver,
            documentUriString.toUri(),
            newDisplayName,
        )?.toString()
    }

    override fun delete(documentUriString: String): Boolean {
        return DocumentsContract.deleteDocument(resolver, documentUriString.toUri())
    }

    override fun requestRefresh(uriString: String): Boolean {
        return runCatching { resolver.refresh(uriString.toUri(), null, null) }.getOrDefault(false)
    }

    override fun isProviderLoading(): Boolean = lastCursorLoading

    override fun observeChanges(
        treeUriString: String,
        activeDocumentUriString: String?,
        onChanged: () -> Unit,
    ): Closeable {
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                onChanged()
            }
        }
        val registered = runCatching {
            val treeUri = treeUriString.toUri()
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
                treeUri,
                DocumentsContract.getTreeDocumentId(treeUri),
            )
            val uris = LinkedHashSet<String>().apply {
                add(treeUriString)
                add(childrenUri.toString())
                if (!activeDocumentUriString.isNullOrBlank()) add(activeDocumentUriString)
                addAll(observedCursorNotificationUris)
            }
            for (raw in uris) {
                runCatching {
                    resolver.registerContentObserver(raw.toUri(), true, observer)
                }
            }
            true
        }.getOrDefault(false)

        if (!registered) {
            return Closeable {}
        }
        return Closeable {
            runCatching { resolver.unregisterContentObserver(observer) }
        }
    }

    private companion object {
        const val MARKDOWN_MIME = "text/markdown"
        const val MAX_CURSOR_NOTIFICATION_URIS = 16
        const val RW_FLAGS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val CHILD_PROJECTION = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
            DocumentsContract.Document.COLUMN_SIZE,
        )
    }
}
