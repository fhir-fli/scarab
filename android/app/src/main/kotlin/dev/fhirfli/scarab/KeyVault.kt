package dev.fhirfli.scarab

import android.app.KeyguardManager
import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/**
 * The app's vault (Dart: lib/core/security/key_vault.dart).
 *
 * One AES-256-GCM key in the Android Keystore, held in StrongBox where the
 * phone has it and in the TEE otherwise; a phone with neither is refused.
 * The key can be used only right after the person confirms the phone's
 * screen lock, every time: setUserAuthenticationParameters(0,
 * AUTH_DEVICE_CREDENTIAL). "0" means each use needs its own confirmation,
 * the strongest setting MASTG-TEST-0330 names; the confirmation is bound to
 * the one operation through BiometricPrompt's CryptoObject, which Android
 * allows for the device credential from API 30 (the app's minSdk).
 *
 * A second key, for fingerprint or face sign-in (Grey, 2026-11-29), can be
 * used only right after a strong (Class 3) biometric match, every time:
 * setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG), the match bound
 * to the one operation by the CryptoObject. setInvalidatedByBiometricEnrollment
 * (true) makes Android invalidate it when a fingerprint or face is added or
 * all are removed, so a finger added later cannot open it. Each unmatched
 * try is sent to Dart as it happens ("unmatched"), which counts it on disk;
 * Dart says how many tries are left ("allowed") and the prompt stops there
 * (NIST SP 800-63B-4 §3.2.3, read 2026-11-29: "no more than five consecutive
 * failed authentication attempts"), so the limit holds across prompts.
 *
 * Removing or resetting the phone's screen lock destroys the key
 * ("irreversibly invalidated once the secure lock screen is disabled",
 * KeyGenParameterSpec.Builder.setUserAuthenticationRequired).
 *
 * What the key encrypts (each account's PIN-locked copy of the store key)
 * lives in noBackupFilesDir, which Android never backs up.
 */
class KeyVault(
    private val activity: FragmentActivity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "scarab/key_vault"
        private const val ALIAS = "scarab_vault_key"
        private const val BIOMETRIC_ALIAS = "scarab_biometric_key"
        private const val PROBE = "scarab_vault_probe"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val TAG_BITS = 128
        private val NAME = Regex("^[A-Za-z0-9_-]{1,80}$")
    }

    private val keyStore: KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private val dir: File get() = File(activity.noBackupFilesDir, "vault").apply { mkdirs() }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> result.success(status())
                "put" -> put(call.argument<String>("name")!!, call.argument<ByteArray>("secret")!!, Prompt.from(call), result)
                "get" -> get(call.argument<String>("name")!!, Prompt.from(call), result)
                "remove" -> {
                    file(call.argument<String>("name")!!).delete()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error("invalidated", e.message, null)
        } catch (e: Exception) {
            result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    private fun status(): Map<String, Any> {
        val keyguard = activity.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        val lockSet = keyguard.isDeviceSecure
        // A key needing the screen lock cannot be made without one. The
        // level is read from the vault key if it exists, otherwise from a
        // probe key made the same way and deleted at once: making the vault
        // key here would hide that an earlier one was destroyed.
        val level = when {
            !lockSet -> "none"
            keyStore.containsAlias(ALIAS) -> securityLevel(keyStore.getKey(ALIAS, null) as SecretKey)
            else -> try {
                securityLevel(generateEither(PROBE))
            } finally {
                keyStore.deleteEntry(PROBE)
            }
        }
        val biometric = when (BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG)) {
            BiometricManager.BIOMETRIC_SUCCESS -> "available"
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "notEnrolled"
            else -> "none"
        }
        return mapOf(
            "screenLockSet" to lockSet,
            "securityLevel" to level,
            "platform" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            "biometric" to biometric,
        )
    }

    /** What the prompt says, and which key and confirmation a call uses. */
    private class Prompt(
        val biometric: Boolean,
        val title: String,
        val subtitle: String,
        /** Under the subtitle, screen lock only: not the Scarab PIN or password. */
        val description: String?,
        val cancel: String,
        /** Unmatched fingerprints or faces this prompt may take. */
        val allowed: Int,
    ) {
        val alias get() = if (biometric) BIOMETRIC_ALIAS else ALIAS
        /** The error code for a key Android has invalidated. */
        val invalidated get() = if (biometric) "biometricChanged" else "invalidated"

        companion object {
            fun from(call: MethodCall): Prompt {
                val biometric = call.argument<String>("gate") == "biometric"
                return Prompt(
                    biometric,
                    call.argument<String>("title") ?: "Sign in to Scarab",
                    call.argument<String>("subtitle")
                        ?: if (biometric) "Use your fingerprint or face" else "Use the code that unlocks this phone",
                    if (biometric) null
                    else call.argument<String>("description") ?: "This is not your Scarab PIN or password.",
                    call.argument<String>("cancel") ?: "Use PIN or password",
                    call.argument<Int>("allowed") ?: 0,
                )
            }
        }
    }

    private fun put(name: String, secret: ByteArray, prompt: Prompt, result: MethodChannel.Result) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.ENCRYPT_MODE, keyForWriting(prompt.alias))
        } catch (e: KeyPermanentlyInvalidatedException) {
            if (!prompt.biometric) throw e
            // The fingerprints changed since the biometric key was made: it
            // can never be used again, so a new one replaces it.
            keyStore.deleteEntry(BIOMETRIC_ALIAS)
            cipher.init(Cipher.ENCRYPT_MODE, keyForWriting(BIOMETRIC_ALIAS))
        }
        confirm(cipher, prompt, result) { c ->
            val sealed = c.doFinal(secret)
            // iv length, iv, ciphertext with tag.
            val iv = c.iv
            val tmp = File(dir, "$name.tmp")
            tmp.outputStream().use { out ->
                out.write(iv.size)
                out.write(iv)
                out.write(sealed)
                out.fd.sync()
            }
            if (!tmp.renameTo(file(name))) throw IllegalStateException("could not store $name")
            null
        }
    }

    private fun get(name: String, prompt: Prompt, result: MethodChannel.Result) {
        val f = file(name)
        if (!f.exists()) {
            result.success(null)
            return
        }
        val bytes = f.readBytes()
        val ivLen = bytes[0].toInt()
        val iv = bytes.copyOfRange(1, 1 + ivLen)
        val sealed = bytes.copyOfRange(1 + ivLen, bytes.size)
        // Something was stored but the key that sealed it is gone: Android
        // deletes a screen-lock-bound key when the screen lock is removed.
        val key = keyStore.getKey(prompt.alias, null) as SecretKey?
        if (key == null) {
            result.error(prompt.invalidated, "vault key missing", null)
            return
        }
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error(prompt.invalidated, e.message, null)
            return
        }
        confirm(cipher, prompt, result) { c ->
            try {
                c.doFinal(sealed)
            } catch (e: AEADBadTagException) {
                // Sealed by an earlier key under the same name.
                throw KeyPermanentlyInvalidatedException("sealed by a destroyed key")
            }
        }
    }

    /**
     * Asks for the phone's screen lock, or a strong fingerprint or face match,
     * then runs [use] with the unlocked cipher. Answers [result] exactly once.
     */
    private fun confirm(cipher: Cipher, words: Prompt, result: MethodChannel.Result, use: (Cipher) -> Any?) {
        if (words.biometric && words.allowed <= 0) {
            result.error("biometricLockedOut", "no tries left", null)
            return
        }
        var failures = 0
        var answered = false
        fun answer(block: () -> Unit) {
            if (answered) return
            answered = true
            block()
        }
        lateinit var prompt: BiometricPrompt
        prompt = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) = answer {
                    try {
                        result.success(use(r.cryptoObject!!.cipher!!))
                    } catch (e: KeyPermanentlyInvalidatedException) {
                        result.error(words.invalidated, e.message, null)
                    } catch (e: Exception) {
                        result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }

                override fun onAuthenticationError(code: Int, message: CharSequence) = answer {
                    when (code) {
                        BiometricPrompt.ERROR_USER_CANCELED,
                        BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                        BiometricPrompt.ERROR_CANCELED -> result.error("cancelled", message.toString(), null)
                        BiometricPrompt.ERROR_LOCKOUT,
                        BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> result.error("biometricLockedOut", message.toString(), null)
                        else -> result.error("failure", "prompt error $code: $message", null)
                    }
                }

                // A finger or face not matched; the prompt stays up. For the
                // screen lock, a wrong entry is throttled by the phone.
                override fun onAuthenticationFailed() {
                    if (!words.biometric) return
                    if (answered) return
                    failures++
                    channel.invokeMethod("unmatched", null)
                    if (failures >= words.allowed) {
                        answer { result.error("biometricLockedOut", "too many tries", null) }
                        prompt.cancelAuthentication()
                    }
                }
            },
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(words.title)
            .setSubtitle(words.subtitle)
            .apply {
                if (words.biometric) {
                    setAllowedAuthenticators(BIOMETRIC_STRONG)
                    // Required when the device credential is not allowed: the
                    // way back to the PIN or password.
                    setNegativeButtonText(words.cancel)
                } else {
                    setAllowedAuthenticators(DEVICE_CREDENTIAL)
                    setDescription(words.description)
                }
            }
            .build()
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private fun file(name: String): File {
        require(NAME.matches(name)) { "bad vault name" }
        return File(dir, name)
    }

    private fun keyForWriting(alias: String): SecretKey =
        (keyStore.getKey(alias, null) as SecretKey?) ?: generateEither(alias)

    private fun generateEither(alias: String): SecretKey = try {
        generate(alias, strongBox = true)
    } catch (e: StrongBoxUnavailableException) {
        generate(alias, strongBox = false)
    }

    private fun generate(alias: String, strongBox: Boolean): SecretKey {
        val biometric = alias == BIOMETRIC_ALIAS
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setUserAuthenticationParameters(
                0,
                if (biometric) KeyProperties.AUTH_BIOMETRIC_STRONG else KeyProperties.AUTH_DEVICE_CREDENTIAL,
            )
            .setInvalidatedByBiometricEnrollment(biometric)
            .setIsStrongBoxBacked(strongBox)
            .apply {
                // Unusable while the phone is locked. Available from API 28,
                // but used from API 35: reported broken on Android 12-14 and
                // fixed in 15 (secondary source; unmeasured here).
                if (Build.VERSION.SDK_INT >= 35) setUnlockedDeviceRequired(true)
            }
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }
            .generateKey()
    }

    private fun securityLevel(key: SecretKey): String {
        val info = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            .getKeySpec(key, KeyInfo::class.java) as KeyInfo
        if (Build.VERSION.SDK_INT >= 31) {
            return when (info.securityLevel) {
                KeyProperties.SECURITY_LEVEL_STRONGBOX -> "strongbox"
                KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT -> "tee"
                KeyProperties.SECURITY_LEVEL_SOFTWARE -> "software"
                // "in secure hardware" with the kind not reported: secure
                // hardware all the same, so treated as the TEE.
                KeyProperties.SECURITY_LEVEL_UNKNOWN_SECURE -> "tee"
                else -> "unknown"
            }
        }
        @Suppress("DEPRECATION")
        return if (info.isInsideSecureHardware) "tee" else "software"
    }
}
