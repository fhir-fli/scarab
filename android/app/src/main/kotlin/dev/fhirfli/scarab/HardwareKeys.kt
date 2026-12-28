package dev.fhirfli.scarab

import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.InvalidKeyException
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Named keys that can be destroyed, for Tremulator's messages
 * (tremulator docs/F01-STEP3-PLAN.md, "Deleting"; packages/tremulator_keys
 * lib/src/vault.dart). Each name is its own AES-256-GCM key made in the
 * phone's key hardware, StrongBox where there is one, and never leaves it:
 * deleting the key is what erases what it sealed, so no two names share a
 * key. Asks nothing; unusable while the phone is locked from API 35, as
 * the vault's sign-in key (KeyVault.lockedPhoneRefused).
 *
 * Kept apart from KeyVault's keys by [PREFIX], so [names] and [delete]
 * never reach the vault's.
 *
 * Also two readings Tremulator's client needs: the time since the phone
 * started, sleep included (SystemClock.elapsedRealtime: "milliseconds since
 * boot, including time spent in sleep"), and how many times it has started
 * (Settings.Global.BOOT_COUNT, API 24).
 */
class HardwareKeys(private val activity: FragmentActivity) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "scarab/hardware_keys"
        private const val PREFIX = "scarab_hk_"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val TAG_BITS = 128
        private const val IV_BYTES = 12
    }

    private val keyStore: KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    /** One thread: a make, seal or delete of one name runs in the order asked. */
    private val worker = Executors.newSingleThreadExecutor()
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "uptime" -> result.success(SystemClock.elapsedRealtime())
            "bootCount" -> result.success(
                try {
                    Settings.Global.getInt(activity.contentResolver, Settings.Global.BOOT_COUNT)
                } catch (e: Settings.SettingNotFoundException) {
                    null
                },
            )
            "make" -> offMain(result) { make(alias(call)) }
            "seal" -> offMain(result) { seal(alias(call), call.argument<ByteArray>("plain")!!) }
            "open" -> offMain(result) { open(alias(call), call.argument<ByteArray>("sealed")!!) }
            "delete" -> offMain(result) { keyStore.deleteEntry(alias(call)); null }
            "names" -> offMain(result) { names(call.argument<String>("prefix")!!) }
            "level" -> offMain(result) { level(alias(call)) }
            else -> result.notImplemented()
        }
    }

    private fun alias(call: MethodCall): String {
        val name = call.argument<String>("name")!!
        require(name.isNotEmpty()) { "a key name is not empty" }
        return PREFIX + name
    }

    private fun offMain(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            val answer = try {
                Result.success(work())
            } catch (e: Exception) {
                Result.failure(e)
            }
            main.post {
                answer.fold(result::success) { e ->
                    when (e) {
                        is MissingKey -> result.error("missing", e.message, null)
                        is AEADBadTagException -> result.error("changed", "the sealed bytes were changed", null)
                        is InvalidKeyException ->
                            if (deviceLocked(e)) result.error("locked", e.message, null)
                            else result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
                        else -> result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
            }
        }
    }

    /**
     * Whether [e] is the key store refusing a key made with
     * setUnlockedDeviceRequired while the phone is locked. keystore2
     * answers KM_ERROR_DEVICE_LOCKED (enforcements.rs "device is locked",
     * seen in the log of an Android 16 emulator run 2026-12-27), which the
     * framework wraps as InvalidKeyException("Keystore operation failed")
     * with an android.security.KeyStoreException cause
     * (KeyStoreCryptoOperationUtils.getInvalidKeyException, android-36
     * sources). Its public code for DEVICE_LOCKED is
     * ERROR_USER_AUTHENTICATION_REQUIRED (KeyStoreException
     * sErrorCodeToFailureInfo); these keys need no user authentication, so
     * that code means the lock. Only from API 35 are they gated.
     */
    private fun deviceLocked(e: InvalidKeyException): Boolean {
        if (Build.VERSION.SDK_INT < 35) return false
        val cause = e.cause as? android.security.KeyStoreException ?: return false
        return cause.numericErrorCode == android.security.KeyStoreException.ERROR_USER_AUTHENTICATION_REQUIRED
    }

    private class MissingKey(alias: String) : Exception("no key ${alias.removePrefix(PREFIX)}")

    private fun key(alias: String): SecretKey =
        keyStore.getKey(alias, null) as SecretKey? ?: throw MissingKey(alias)

    private fun make(alias: String): Any? {
        if (keyStore.containsAlias(alias)) return null
        try {
            generate(alias, strongBox = true)
        } catch (e: StrongBoxUnavailableException) {
            generate(alias, strongBox = false)
        }
        return null
    }

    private fun generate(alias: String, strongBox: Boolean) {
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setIsStrongBoxBacked(strongBox)
            .apply { if (Build.VERSION.SDK_INT >= 35) setUnlockedDeviceRequired(true) }
            .build()
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }
            .generateKey()
    }

    /** The iv the hardware chose, then the ciphertext with its tag. */
    private fun seal(alias: String, plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key(alias)) }
        val sealed = cipher.doFinal(plain)
        val iv = cipher.iv
        check(iv.size == IV_BYTES) { "unexpected iv length ${iv.size}" }
        return iv + sealed
    }

    private fun open(alias: String, sealed: ByteArray): ByteArray {
        val key = key(alias)
        if (sealed.size < IV_BYTES + TAG_BITS / 8) throw AEADBadTagException("too short")
        val cipher = Cipher.getInstance(TRANSFORMATION).apply {
            init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, sealed, 0, IV_BYTES))
        }
        return cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }

    /** Where the key lives: strongbox, tee, software or unknown (API 31 KeyInfo). */
    private fun level(alias: String): String {
        val key = key(alias)
        val info = javax.crypto.SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            .getKeySpec(key, android.security.keystore.KeyInfo::class.java) as android.security.keystore.KeyInfo
        if (Build.VERSION.SDK_INT < 31) return "unknown"
        return when (info.securityLevel) {
            KeyProperties.SECURITY_LEVEL_STRONGBOX -> "strongbox"
            KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT -> "tee"
            KeyProperties.SECURITY_LEVEL_SOFTWARE -> "software"
            else -> "unknown"
        }
    }

    private fun names(prefix: String): List<String> =
        keyStore.aliases().toList()
            .filter { it.startsWith(PREFIX + prefix) }
            .map { it.removePrefix(PREFIX) }
            .sorted()
}
