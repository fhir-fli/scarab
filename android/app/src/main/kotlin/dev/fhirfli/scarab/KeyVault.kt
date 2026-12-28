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
import java.util.concurrent.Executors
import javax.crypto.IllegalBlockSizeException
import java.nio.ByteBuffer
import java.security.Key
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.UnrecoverableKeyException
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.AEADBadTagException
import javax.crypto.BadPaddingException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource
import javax.crypto.spec.SecretKeySpec

/**
 * The app's vault (Dart: lib/core/security/key_vault.dart).
 *
 * One RSA-2048 key pair in the Android Keystore, held in StrongBox where the
 * phone has it and in the TEE otherwise; a phone with neither is refused.
 * The private key can be used only right after the person confirms the
 * phone's screen lock, every time: setUserAuthenticationParameters(0,
 * AUTH_DEVICE_CREDENTIAL). "0" means each use needs its own confirmation,
 * the strongest setting MASTG-TEST-0330 names; the confirmation is bound to
 * the one operation through BiometricPrompt's CryptoObject, which Android
 * allows for the device credential from API 30 (the app's minSdk).
 *
 * Storing asks nothing; reading asks every time. Each secret is sealed
 * with a fresh AES-256-GCM key, and that key with the public key
 * (RSA-OAEP): "This authorization applies only to secret key and private
 * key operations. Public key operations are not restricted."
 * (KeyGenParameterSpec.Builder.setUserAuthenticationRequired, read
 * 2026-12-16). Only the private key can open what was sealed, so every
 * read still needs the screen lock. The iPhone vault works the same way
 * (ios/Runner/KeyVault.swift: Secure Enclave public key to seal, private
 * key behind the passcode to open). Grey, 2026-12-16: first setup should
 * not ask for the screen lock twice; with a key that needs the screen
 * lock to seal, it asked once per secret stored.
 *
 * So storing needs no screen lock: anything that can write the vault
 * folder could put a file there, as it could delete one. It cannot read
 * one, and a file it puts opens to nothing without the store key, which
 * only a sign-in yields.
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
 * A third key, for the everyday sign-in (Grey, 2026-12-17: two prompts at
 * every sign-in is "not a usable design"), asks nothing: AES-256-GCM in the
 * same hardware, no confirmation, unusable while the phone is locked (API
 * 35 and up, lockedPhoneRefused). The PIN is then the one thing a sign-in
 * asks, and what it seals cannot be opened off this phone. It is tied to
 * the screen-lock pair: whenever that pair is gone or invalidated (the
 * screen lock was removed or reset), this key is deleted too and its files
 * read as invalidated, so removing the screen lock still ends access as it
 * did before.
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
        private const val ALIAS = "scarab_vault_pair"
        private const val BIOMETRIC_ALIAS = "scarab_biometric_key"
        private const val SIGN_IN_ALIAS = "scarab_sign_in_key"
        private const val PROBE = "scarab_vault_probe"
        /** Android 11's text for a pair it invalidated (screenLockPrivateKey). */
        private const val ANDROID_11_INVALIDATED = "User changed or deleted their auth credentials"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val TAG_BITS = 128
        private const val WRAP = "RSA/ECB/OAEPWithSHA-256AndMGF1Padding"
        /**
         * Set once [notInvalidated] has found the screen-lock pair alive.
         * Here, not on the instance: MainActivity makes a KeyVault each
         * time its Flutter engine is configured, and this holds for the
         * process.
         */
        @Volatile private var pairFoundAlive = false
        /**
         * SHA-256 for OAEP, SHA-1 for its MGF1: a Keystore RSA key allows
         * only SHA-1 for MGF1 unless setMgf1Digests names others
         * (KeyGenParameterSpec.Builder.setMgf1Digests: "The default digest
         * for MGF1 is SHA-1"), and that method is not in API 30. Stated on
         * both sides so no provider default decides it.
         */
        private val OAEP = OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT)
        /** First byte of a screen-lock file: sealed under the key pair. */
        private const val FORMAT_PAIR: Int = 2
        /** First byte of a sign-in file: sealed under the sign-in key. */
        private const val FORMAT_SIGN_IN: Int = 3
        private const val AES_KEY_BYTES = 32
        private val NAME = Regex("^[A-Za-z0-9_-]{1,80}$")
    }

    private val keyStore: KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    /**
     * Where key pairs are made and secrets sealed, off the main thread: an
     * RSA-2048 pair is made in the security hardware, and StrongBox is
     * "slower" (developer.android.com/privacy-and-security/keystore); its
     * time on a StrongBox phone is unmeasured. One thread, so stores and
     * status checks run in the order they were asked.
     */
    private val worker = Executors.newSingleThreadExecutor()
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    /** Runs [work] on [worker] and answers [result] on the main thread. */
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
                        is KeyPermanentlyInvalidatedException -> result.error("invalidated", e.message, null)
                        else -> result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
            }
        }
    }
    private val dir: File get() = File(activity.noBackupFilesDir, "vault").apply { mkdirs() }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> offMain(result) { status() }
                "put" -> {
                    val prompt = Prompt.from(call)
                    val name = call.argument<String>("name")!!
                    val secret = call.argument<ByteArray>("secret")!!
                    if (call.argument<String>("gate") == "unlockedPhone") offMain(result) { putSignIn(name, secret) }
                    else if (prompt.biometric) putBiometric(name, secret, prompt, result)
                    else offMain(result) { putSealed(name, secret) }
                }
                "get" -> {
                    val prompt = Prompt.from(call)
                    val name = call.argument<String>("name")!!
                    if (call.argument<String>("gate") == "unlockedPhone") offMain(result) { getSignIn(name) }
                    else if (prompt.biometric) getBiometric(name, prompt, result) else getSealed(name, prompt, result)
                }
                "remove" -> {
                    file(call.argument<String>("name")!!).delete()
                    result.success(null)
                }
                "prepare" -> offMain(result) { prepare() }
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
        // probe key behind the screen lock, deleted at once: making the vault
        // key here would hide that an earlier one was destroyed. The probe
        // is EC P-256, not the RSA-2048 the vault key is: on a Pixel 7 a
        // StrongBox RSA pair took 2.0, 7.4, 10.9 and 33.3 s (2026-12-26
        // logs), and the starting screen waited for the probe.
        val level = when {
            !lockSet -> "none"
            else -> screenLockPrivateKey()?.let(::securityLevel) ?: try {
                securityLevel(generateProbeEither())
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
        /** The subtitle of the second prompt, after the first one took too long. */
        val retry: String,
    ) {
        /** The second prompt: the retry words, and the tries still left. */
        fun again(usedTries: Int) = Prompt(biometric, title, retry, description, cancel, allowed - usedTries, retry)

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
                    call.argument<String>("retry") ?: "That took too long. Please try again.",
                )
            }
        }
    }

    /**
     * Seals [secret] under the screen-lock key pair and stores it under
     * [name]. Asks nothing: only the public key is used.
     *
     * File: FORMAT_PAIR, the wrapped key's length (2 bytes), the AES key
     * wrapped by the public key, the iv length, the iv, then the secret
     * under the AES key with its tag.
     */
    private fun putSealed(name: String, secret: ByteArray): Any? {
        val sealKey = publicKeyForWriting()
        val aesKey = ByteArray(AES_KEY_BYTES).also { SecureRandom().nextBytes(it) }
        try {
            val wrapped = Cipher.getInstance(WRAP).run {
                init(Cipher.ENCRYPT_MODE, sealKey, OAEP)
                doFinal(aesKey)
            }
            val aes = Cipher.getInstance(TRANSFORMATION).apply {
                init(Cipher.ENCRYPT_MODE, SecretKeySpec(aesKey, "AES"))
            }
            val sealed = aes.doFinal(secret)
            val iv = aes.iv
            writeAtomically(name) { out ->
                out.write(FORMAT_PAIR)
                out.write(ByteBuffer.allocate(2).putShort(wrapped.size.toShort()).array())
                out.write(wrapped)
                out.write(iv.size)
                out.write(iv)
                out.write(sealed)
            }
        } finally {
            // SecretKeySpec keeps its own copy, which cannot be cleared;
            // it is unreachable once this returns.
            aesKey.fill(0)
        }
        return null
    }

    /**
     * Makes the screen-lock key pair and the sign-in key if either is
     * missing, asking nothing, so first setup does not wait for them: the
     * pair took 2,001 ms in StrongBox on a Pixel 7 (2026-12-26 log). On
     * [worker], so a store asked for meanwhile waits for it rather than
     * making a second pair. A key already made is not touched or checked.
     */
    private fun prepare(): Any? {
        if (screenLockPrivateKey() == null) replacePair()
        if (keyStore.getKey(SIGN_IN_ALIAS, null) == null) generateSignInEither()
        return null
    }

    /**
     * The screen-lock private key, or null when there is none. Android 11
     * reports a pair it invalidated (screen lock removed) here, as an
     * UnrecoverableKeyException with only the message of the
     * KeyPermanentlyInvalidatedException it replaced
     * (AndroidKeyStoreSpi.engineGetKey, android11-release, read 2026-12-27);
     * measured on an Android 11 emulator 2026-12-27, lock removed and set
     * again. That pair can never be used again, so it reads as missing, as
     * Android 12 and later leave it: their key store deletes screen-lock
     * keys when the lock is removed (keystore2 super_key.rs reset_user,
     * android12-release and android14-release, read 2026-12-27; Android 12,
     * 13, 14 and 16 emulators, same day). With [delete], on [worker] only,
     * it is also deleted, with the sign-in key tied to it: a delete from the
     * main thread could remove a pair the worker had just made. Any other
     * failure is thrown: deleting the pair destroys every account's copy.
     */
    private fun screenLockPrivateKey(delete: Boolean = true): PrivateKey? = try {
        keyStore.getKey(ALIAS, null) as PrivateKey?
    } catch (e: UnrecoverableKeyException) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S || e.message != ANDROID_11_INVALIDATED) throw e
        if (delete) {
            deletePair()
            keyStore.deleteEntry(SIGN_IN_ALIAS)
        }
        null
    }

    /**
     * Deletes the screen-lock pair. Android 11 removes an invalidated key's
     * files and then reports failure, as it cannot decrypt them to tell the
     * secure hardware (KeyStore::del, android11-release: deleteBlobs before
     * the error is returned). On an Android 11 emulator, 2026-12-27, the
     * delete threw KeyStoreException "Failed to delete entry" after the key
     * store logged "Failed to decrypt blob" and "get keyblob failed 17", and
     * the entry was gone. The failure is thrown only if the entry is still
     * there.
     */
    private fun deletePair() {
        try {
            keyStore.deleteEntry(ALIAS)
        } catch (e: java.security.KeyStoreException) {
            if (keyStore.containsAlias(ALIAS)) throw e
        }
    }

    /**
     * Makes a new screen-lock pair in place of a missing or invalidated one
     * (a stale certificate entry without its key goes too). The sign-in key
     * goes with the old pair, whichever call finds it first: otherwise
     * sign-in copies made before the screen lock was removed would open
     * again under the new pair.
     */
    private fun replacePair() {
        deletePair()
        keyStore.deleteEntry(SIGN_IN_ALIAS)
        generatePairEither(ALIAS)
    }

    /**
     * The public key to seal with, made with its pair the first time. A pair
     * whose private key Android has invalidated is replaced here, as sealing
     * with it would succeed and every later read fail: sealing alone never
     * touches the private key (notInvalidated). No emulator left such a pair
     * in place (Android 11 to 16, 2026-12-27), but the exception is final:
     * refusing would block every store for good, recovery included.
     */
    private fun publicKeyForWriting(): PublicKey {
        val privateKey = screenLockPrivateKey()
        if (privateKey == null) {
            replacePair()
        } else {
            try {
                notInvalidated(privateKey)
            } catch (e: KeyPermanentlyInvalidatedException) {
                replacePair()
            }
        }
        // Encrypted by the default provider, outside the Keystore: the
        // public key is not secret, and a plain copy keeps any Keystore
        // check off the path.
        val encoded = keyStore.getCertificate(ALIAS).publicKey.encoded
        return KeyFactory.getInstance(KeyProperties.KEY_ALGORITHM_RSA).generatePublic(X509EncodedKeySpec(encoded))
    }

    private fun getSealed(name: String, prompt: Prompt, result: MethodChannel.Result) {
        val f = file(name)
        if (!f.exists()) {
            result.success(null)
            return
        }
        val bytes = ByteBuffer.wrap(f.readBytes())
        if (bytes.get().toInt() != FORMAT_PAIR) {
            result.error("failure", "$name is not in the key-pair format", null)
            return
        }
        val wrapped = ByteArray(bytes.short.toInt() and 0xffff).also { bytes.get(it) }
        val iv = ByteArray(bytes.get().toInt() and 0xff).also { bytes.get(it) }
        val sealed = ByteArray(bytes.remaining()).also { bytes.get(it) }
        // Something was stored but the key that sealed it is gone: Android
        // deletes a screen-lock-bound key when the screen lock is removed.
        // Main thread: found, not deleted (screenLockPrivateKey).
        val privateKey = screenLockPrivateKey(delete = false)
        if (privateKey == null) {
            result.error(prompt.invalidated, "vault key missing", null)
            return
        }
        fun reader() = Cipher.getInstance(WRAP).apply { init(Cipher.DECRYPT_MODE, privateKey, OAEP) }
        // The read that finds an invalidated key is the one the prompt
        // confirms, so no second one is left open (see notInvalidated).
        var first: Cipher? = try {
            reader()
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error(prompt.invalidated, e.message, null)
            return
        }
        confirm({ first?.also { first = null } ?: reader() }, prompt, result) { c ->
            val aesKey = try {
                c.doFinal(wrapped)
            } catch (e: Exception) {
                // A dropped operation goes to the retry in [confirm].
                if (dropped(e)) throw e
                // Sealed by an earlier pair under the same alias. A failed
                // OAEP unwrap can surface as either exception: Android makes
                // BadPaddingException only of KM_ERROR_INVALID_ARGUMENT and
                // IllegalBlockSizeException of other errors
                // (AndroidKeyStoreCipherSpiBase), and AOSP's KeyMint returns
                // KM_ERROR_UNKNOWN_ERROR for it (review 2026-12-16).
                if (e is BadPaddingException || e is IllegalBlockSizeException) {
                    throw KeyPermanentlyInvalidatedException("sealed by a destroyed key")
                }
                throw e
            }
            try {
                Cipher.getInstance(TRANSFORMATION).run {
                    init(Cipher.DECRYPT_MODE, SecretKeySpec(aesKey, "AES"), GCMParameterSpec(TAG_BITS, iv))
                    doFinal(sealed)
                }
            } finally {
                aesKey.fill(0)
            }
        }
    }

    /**
     * Seals [secret] under the sign-in key and stores it under [name]. Asks
     * nothing. File: FORMAT_SIGN_IN, the iv length, the iv, then the secret
     * with its tag.
     */
    private fun putSignIn(name: String, secret: ByteArray): Any? {
        screenLockKeyAlive()
        val key = (keyStore.getKey(SIGN_IN_ALIAS, null) as SecretKey?) ?: generateSignInEither()
        val aes = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key) }
        val sealed = aes.doFinal(secret)
        val iv = aes.iv
        writeAtomically(name) { out ->
            out.write(FORMAT_SIGN_IN)
            out.write(iv.size)
            out.write(iv)
            out.write(sealed)
        }
        return null
    }

    /** The secret sealed under the sign-in key as [name], or null. Asks nothing. */
    private fun getSignIn(name: String): ByteArray? {
        val f = file(name)
        if (!f.exists()) return null
        val bytes = ByteBuffer.wrap(f.readBytes())
        require(bytes.get().toInt() == FORMAT_SIGN_IN) { "$name is not in the sign-in format" }
        val iv = ByteArray(bytes.get().toInt() and 0xff).also { bytes.get(it) }
        val sealed = ByteArray(bytes.remaining()).also { bytes.get(it) }
        screenLockKeyAlive()
        val key = keyStore.getKey(SIGN_IN_ALIAS, null) as SecretKey?
            ?: throw KeyPermanentlyInvalidatedException("sign-in key missing")
        return try {
            Cipher.getInstance(TRANSFORMATION).run {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
                doFinal(sealed)
            }
        } catch (e: AEADBadTagException) {
            // Sealed by an earlier sign-in key under the same alias.
            throw KeyPermanentlyInvalidatedException("sealed by a destroyed key")
        }
    }

    /**
     * Throws KeyPermanentlyInvalidatedException when Android has invalidated
     * the screen-lock private key, which a key needing only the screen lock
     * is when the lock is removed. Only starting a read with the key shows
     * that. Starting one asks nothing, but Android's Cipher class cannot
     * abort it and it is never used, so it holds one of the secure
     * hardware's operation slots until garbage collection (Pixel 7
     * StrongBox: TOO_MANY_OPERATIONS from about the fifth one open, measured
     * 2026-12-26).
     *
     * From Android 12 the key store deletes such keys when the lock is
     * removed (keystore2 super_key.rs reset_user, android12-release and
     * android14-release; Android 15 moved it to maintenance.rs
     * on_user_lskf_removed), so the missing key, which callers check first,
     * finds it: measured on Android 12, 13, 14 and 16 emulators 2026-12-27,
     * lock removed and set again, the key was gone
     * (integration_test/lock_removed_key_test.dart). There the read is
     * started once per process, until it finds the pair alive. On Android
     * 11 getKey reports such a pair (screenLockPrivateKey), and the read is
     * started every time.
     */
    private fun notInvalidated(privateKey: PrivateKey) {
        val deletesOnRemoval = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
        if (deletesOnRemoval && pairFoundAlive) return
        Cipher.getInstance(WRAP).init(Cipher.DECRYPT_MODE, privateKey, OAEP)
        if (deletesOnRemoval) pairFoundAlive = true
    }


    /**
     * Throws KeyPermanentlyInvalidatedException, and deletes the sign-in
     * key, when the screen-lock pair is gone or invalidated or no screen
     * lock is set: the sign-in key needs no confirmation, so Android would
     * not invalidate it when the screen lock is removed (notInvalidated).
     */
    private fun screenLockKeyAlive() {
        val keyguard = activity.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        val privateKey = screenLockPrivateKey()
        try {
            if (!keyguard.isDeviceSecure) throw KeyPermanentlyInvalidatedException("no screen lock")
            if (privateKey == null) throw KeyPermanentlyInvalidatedException("vault key missing")
            notInvalidated(privateKey)
        } catch (e: KeyPermanentlyInvalidatedException) {
            keyStore.deleteEntry(SIGN_IN_ALIAS)
            throw e
        }
    }

    /**
     * Stores [secret] under the fingerprint-or-face key. Asks for a match:
     * that key is symmetric, so sealing uses it too. Turning fingerprint or
     * face on is the one store that asks.
     */
    private fun putBiometric(name: String, secret: ByteArray, prompt: Prompt, result: MethodChannel.Result) {
        fun writer(): Cipher {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            try {
                cipher.init(Cipher.ENCRYPT_MODE, keyForWriting(BIOMETRIC_ALIAS))
            } catch (e: KeyPermanentlyInvalidatedException) {
                // The fingerprints changed since the biometric key was made: it
                // can never be used again, so a new one replaces it.
                keyStore.deleteEntry(BIOMETRIC_ALIAS)
                cipher.init(Cipher.ENCRYPT_MODE, keyForWriting(BIOMETRIC_ALIAS))
            }
            return cipher
        }
        confirm(::writer, prompt, result) { c ->
            val sealed = c.doFinal(secret)
            // iv length, iv, ciphertext with tag.
            val iv = c.iv
            writeAtomically(name) { out ->
                out.write(iv.size)
                out.write(iv)
                out.write(sealed)
            }
            null
        }
    }

    private fun writeAtomically(name: String, body: (java.io.OutputStream) -> Unit) {
        val target = file(name)
        val tmp = File(dir, "$name.tmp")
        tmp.outputStream().use { out ->
            body(out)
            out.fd.sync()
        }
        if (!tmp.renameTo(target)) throw IllegalStateException("could not store $name")
    }

    private fun getBiometric(name: String, prompt: Prompt, result: MethodChannel.Result) {
        val f = file(name)
        if (!f.exists()) {
            result.success(null)
            return
        }
        val bytes = f.readBytes()
        val ivLen = bytes[0].toInt()
        val iv = bytes.copyOfRange(1, 1 + ivLen)
        val sealed = bytes.copyOfRange(1 + ivLen, bytes.size)
        // Something was stored but the key that sealed it is gone.
        val key = keyStore.getKey(prompt.alias, null) as SecretKey?
        if (key == null) {
            result.error(prompt.invalidated, "vault key missing", null)
            return
        }
        fun reader() = Cipher.getInstance(TRANSFORMATION).apply {
            init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
        }
        try {
            reader()
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error(prompt.invalidated, e.message, null)
            return
        }
        confirm(::reader, prompt, result) { c ->
            try {
                c.doFinal(sealed)
            } catch (e: AEADBadTagException) {
                // Sealed by an earlier key under the same name.
                throw KeyPermanentlyInvalidatedException("sealed by a destroyed key")
            }
        }
    }

    /** Whether a prompt from [confirm] is open and not yet answered. */
    private var prompting = false

    /**
     * Asks for the phone's screen lock, or a strong fingerprint or face match,
     * then runs [use] with the unlocked cipher. Answers [result] exactly once.
     *
     * The operation starts when [fresh] makes the cipher, before the prompt,
     * because the confirmation is bound to that one operation. A StrongBox
     * drops an operation left open too long: on the OnePlus CPH2749 (NXP
     * SN220, Android 16) a wait of 20 s worked and 25 s or more failed every
     * time, with INVALID_OPERATION_HANDLE, while the TEE still worked at 40 s
     * (measured 2026-12-08, scarab PR #23). NXP's StrongBox closes its session
     * 20 s after an operation begins (react-native-biometrics PR #111, merged
     * 2026-10-21, same error on a Redmi Note 15 Pro+). So when the operation is
     * found dropped after a confirmation, a fresh one is made and the person
     * is asked once more, as that library does; a second drop is an error.
     */
    private fun confirm(
        fresh: () -> Cipher,
        words: Prompt,
        result: MethodChannel.Result,
        retried: Boolean = false,
        use: (Cipher) -> Any?,
    ) {
        if (words.biometric && words.allowed <= 0) {
            result.error("biometricLockedOut", "no tries left", null)
            return
        }
        // One prompt at a time. androidx.biometric keeps one callback per
        // activity: a second BiometricPrompt made while the first is up
        // takes the first one's answer, and the first call is never
        // answered (review of #71; measured on the emulator 2026-12-21 with
        // two reads planted at once). The second is answered as a person
        // who cancelled; the first goes on.
        if (prompting && !retried) {
            result.error("cancelled", "another prompt is open", null)
            return
        }
        val cipher = fresh()
        prompting = true
        try {
            show(cipher, fresh, words, result, retried, use)
        } catch (e: Exception) {
            prompting = false
            throw e
        }
    }

    /** [confirm] once one prompt may open: builds it and shows it. */
    private fun show(
        cipher: Cipher,
        fresh: () -> Cipher,
        words: Prompt,
        result: MethodChannel.Result,
        retried: Boolean,
        use: (Cipher) -> Any?,
    ) {
        var failures = 0
        var answered = false
        fun answer(block: () -> Unit) {
            if (answered) return
            answered = true
            prompting = false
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
                    } catch (e: Exception) {
                        when {
                            e is KeyPermanentlyInvalidatedException -> result.error(words.invalidated, e.message, null)
                            !dropped(e) -> result.error("failure", "${e.javaClass.simpleName}: ${e.message}", null)
                            retried -> result.error("expired", "the vault operation was dropped twice", null)
                            // After the first prompt has closed (500 ms, as the
                            // library found the second prompt needs).
                            // Held as open across the wait, so no other
                            // prompt starts before the second one.
                            else -> {
                                prompting = true
                                android.os.Handler(activity.mainLooper).postDelayed({
                                    try {
                                        confirm(fresh, words.again(failures), result, retried = true, use = use)
                                    } catch (e2: Exception) {
                                        prompting = false
                                        result.error("failure", "${e2.javaClass.simpleName}: ${e2.message}", null)
                                    }
                                }, 500)
                            }
                        }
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
        // Left before the prompt could show: androidx.biometric 1.1.0's
        // authenticate then logs "Called after onSaveInstanceState()" and
        // returns without ever calling back (BiometricPrompt.authenticateInternal,
        // read in its classes), so the step waited for ever and the lock
        // waited on the step. Measured on the emulator 2026-12-21 with a
        // 3 s gap planted before the prompt: locked, then no one could sign
        // in until the app was stopped. Answered as the person leaving
        // during the prompt is: cancelled.
        if (activity.supportFragmentManager.isStateSaved) {
            answer { result.error("cancelled", "the app was left before the prompt showed", null) }
            return
        }
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    /** Whether [e] says the Keystore had dropped the operation (seen as "Invalid operation handle"). */
    private fun dropped(e: Throwable): Boolean =
        generateSequence(e) { it.cause }.any {
            it.message?.contains("INVALID_OPERATION_HANDLE") == true ||
                it.message?.contains("invalid operation handle", ignoreCase = true) == true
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

    /** The fingerprint-or-face key: AES-256-GCM, a strong match for every use. */
    private fun generate(alias: String, strongBox: Boolean): SecretKey {
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
            .setInvalidatedByBiometricEnrollment(true)
            .setIsStrongBoxBacked(strongBox)
            .apply { lockedPhoneRefused() }
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }
            .generateKey()
    }

    private fun generateSignInEither(): SecretKey = try {
        generateSignIn(strongBox = true)
    } catch (e: StrongBoxUnavailableException) {
        generateSignIn(strongBox = false)
    }

    /** The sign-in key: AES-256-GCM, no confirmation, refused while the phone is locked. */
    private fun generateSignIn(strongBox: Boolean): SecretKey {
        val spec = KeyGenParameterSpec.Builder(
            SIGN_IN_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setIsStrongBoxBacked(strongBox)
            .apply { lockedPhoneRefused() }
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }
            .generateKey()
    }

    private fun generatePairEither(alias: String): PrivateKey = try {
        generatePair(alias, strongBox = true)
    } catch (e: StrongBoxUnavailableException) {
        generatePair(alias, strongBox = false)
    }

    private fun generateProbeEither(): PrivateKey = try {
        generateProbe(strongBox = true)
    } catch (e: StrongBoxUnavailableException) {
        generateProbe(strongBox = false)
    }

    /**
     * Where a key behind the screen lock is made, found quickly: EC P-256,
     * which StrongBox supports ("ECDSA, ECDH P-256",
     * developer.android.com/privacy-and-security/keystore, read 2026-12-26)
     * as it does RSA 2048, and the same fallback as the vault key pair.
     */
    private fun generateProbe(strongBox: Boolean): PrivateKey {
        val spec = KeyGenParameterSpec.Builder(PROBE, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(java.security.spec.ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            .setUserAuthenticationParameters(0, KeyProperties.AUTH_DEVICE_CREDENTIAL)
            .setIsStrongBoxBacked(strongBox)
            .build()
        return KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
            .apply { initialize(spec) }
            .generateKeyPair()
            .private
    }

    /**
     * The screen-lock key pair: RSA-2048 with OAEP (SHA-256), the private
     * key needing the screen lock for every use. StrongBox supports
     * "RSA 2048" (developer.android.com/privacy-and-security/keystore,
     * StrongBox section, read 2026-12-16), and is "slower": time to make
     * the pair on a StrongBox phone is unmeasured.
     */
    private fun generatePair(alias: String, strongBox: Boolean): PrivateKey {
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setKeySize(2048)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            .setUserAuthenticationParameters(0, KeyProperties.AUTH_DEVICE_CREDENTIAL)
            .setIsStrongBoxBacked(strongBox)
            .apply { lockedPhoneRefused() }
            .build()
        return KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore")
            .apply { initialize(spec) }
            .generateKeyPair()
            .private
    }

    /**
     * Unusable while the phone is locked. Available from API 28, but used
     * from API 35: reported broken on Android 12-14 and fixed in 15
     * (secondary source; unmeasured here). Public key operations are not
     * restricted by it (setUnlockedDeviceRequired). From API 35 a store
     * starts no private-key read either (notInvalidated). Scarab writes
     * only while someone is signed in, and it locks when sent to the
     * background.
     */
    private fun KeyGenParameterSpec.Builder.lockedPhoneRefused() {
        if (Build.VERSION.SDK_INT >= 35) setUnlockedDeviceRequired(true)
    }

    private fun securityLevel(key: Key): String {
        val info = when (key) {
            is SecretKey -> SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore").getKeySpec(key, KeyInfo::class.java)
            else -> KeyFactory.getInstance(key.algorithm, "AndroidKeyStore").getKeySpec(key, KeyInfo::class.java)
        } as KeyInfo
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
