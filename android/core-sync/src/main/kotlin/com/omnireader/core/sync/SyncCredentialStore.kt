package com.omnireader.core.sync

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.omnireader.core.model.OmniJson
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

interface SyncCredentialStore {
    suspend fun save(config: WebDavConfig)
    suspend fun load(): WebDavConfig?
    suspend fun clear()
}

class InMemoryCredentialStore(
    initial: WebDavConfig? = null,
) : SyncCredentialStore {
    private var stored: WebDavConfig? = initial

    override suspend fun save(config: WebDavConfig) {
        stored = config
    }

    override suspend fun load(): WebDavConfig? = stored

    override suspend fun clear() {
        stored = null
    }
}

/**
 * Encrypts WebDAV credentials with an Android Keystore AES-256-GCM key before
 * persisting into SharedPreferences. Passwords are never written in plaintext.
 */
class AndroidKeystoreCredentialStore(
    private val context: Context,
    private val keyAlias: String = DEFAULT_KEY_ALIAS,
) : SyncCredentialStore {

    override suspend fun save(config: WebDavConfig) = withContext(Dispatchers.IO) {
        val plainBytes = OmniJson.instance.encodeToString(config).toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val cipherText = cipher.doFinal(plainBytes)

        val combined = ByteArray(1 + iv.size + cipherText.size)
        combined[0] = iv.size.toByte()
        System.arraycopy(iv, 0, combined, 1, iv.size)
        System.arraycopy(cipherText, 0, combined, 1 + iv.size, cipherText.size)

        val encoded = Base64.getEncoder().encodeToString(combined)
        prefs().edit().putString(KEY_PAYLOAD, encoded).apply()
    }

    override suspend fun load(): WebDavConfig? = withContext(Dispatchers.IO) {
        val encoded = prefs().getString(KEY_PAYLOAD, null) ?: return@withContext null
        runCatching {
            val combined = Base64.getDecoder().decode(encoded)
            val ivLen = combined[0].toInt() and 0xff
            val iv = combined.copyOfRange(1, 1 + ivLen)
            val cipherText = combined.copyOfRange(1 + ivLen, combined.size)

            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
            val plain = cipher.doFinal(cipherText).toString(Charsets.UTF_8)
            SyncPayloadJson.decodeFromString<WebDavConfig>(plain)
        }.getOrNull()
    }

    override suspend fun clear() = withContext(Dispatchers.IO) {
        prefs().edit().remove(KEY_PAYLOAD).apply()
    }

    private fun prefs() = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(keyAlias, null) as? SecretKey
        if (existing != null) return existing

        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val DEFAULT_KEY_ALIAS = "omnireader_webdav_aes_gcm_v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
        private const val PREFS_NAME = "omnireader_secure_sync_prefs"
        private const val KEY_PAYLOAD = "encrypted_webdav_config"
    }
}
