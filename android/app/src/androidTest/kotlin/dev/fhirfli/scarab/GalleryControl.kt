package dev.fhirfli.scarab

import android.content.ContentResolver
import android.content.ContentValues
import android.os.Bundle
import android.provider.MediaStore
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

/**
 * The gallery counter's known positive (tool/device_tests/count_gallery.sh).
 * The device tests show Scarab never puts a photo in the phone's gallery by
 * counting gallery items owned by Scarab; a count of 0 means something only
 * if the counter is seen to count an item Scarab does own. Run from the test
 * package, this code runs as Scarab, so the item it adds is owned by Scarab.
 * run_pair.sh adds one, counts, and removes it again. Test builds only.
 */
class GalleryControl {
    private val resolver =
        InstrumentationRegistry.getInstrumentation().targetContext.contentResolver

    @Test
    fun add() {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$PREFIX.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
        }
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
        assertNotNull("the media store refused the control item", uri)
    }

    /**
     * The same, left pending (MediaStore.MediaColumns.IS_PENDING): a photo
     * written but not yet finished. A query hides these unless asked, so
     * the counter must be seen to count one too.
     */
    @Test
    fun addPending() {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$PREFIX-pending.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
        assertNotNull("the media store refused the pending control item", uri)
    }

    @Test
    fun remove() {
        // Pending and trashed items too: a plain delete passes them over,
        // as a plain query does (seen 2026-12-17: the pending one stayed).
        val args = Bundle().apply {
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${MediaStore.Images.Media.DISPLAY_NAME} LIKE ?",
            )
            putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf("$PREFIX%"))
            putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
            putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_INCLUDE)
        }
        val gone = resolver.delete(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, args)
        assertEquals("control items removed", true, gone >= 1)
    }

    private companion object {
        const val PREFIX = "scarab-device-test-control"
    }
}
