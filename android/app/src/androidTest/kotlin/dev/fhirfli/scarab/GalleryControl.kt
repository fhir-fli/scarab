package dev.fhirfli.scarab

import android.content.ContentValues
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

    @Test
    fun remove() {
        val gone = resolver.delete(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            "${MediaStore.Images.Media.DISPLAY_NAME} LIKE ?",
            arrayOf("$PREFIX%"),
        )
        assertEquals("control items removed", true, gone >= 1)
    }

    private companion object {
        const val PREFIX = "scarab-device-test-control"
    }
}
