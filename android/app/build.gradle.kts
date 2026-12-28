import java.io.File
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

val localProps = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun resolveSigningProp(propKey: String, envKey: String): String? =
    localProps.getProperty(propKey)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envKey)?.takeIf { it.isNotBlank() }

fun ensureLocalReleaseKeystore(keystoreFile: File, storePass: String, keyAlias: String, keyPass: String): Boolean {
    if (keystoreFile.exists()) return true
    keystoreFile.parentFile?.mkdirs()
    val javaHome = System.getProperty("java.home")
    val keytoolExe = listOf(
        File(javaHome, "bin/keytool.exe"),
        File(javaHome, "bin/keytool"),
    ).firstOrNull { it.exists() } ?: return false

    return runCatching {
        val proc = ProcessBuilder(
            keytoolExe.absolutePath,
            "-genkeypair",
            "-v",
            "-keystore", keystoreFile.absolutePath,
            "-storetype", "JKS",
            "-keyalg", "RSA",
            "-keysize", "2048",
            "-validity", "10000",
            "-alias", keyAlias,
            "-storepass", storePass,
            "-keypass", keyPass,
            "-dname", "CN=OmniReader Local, OU=Dev, O=OmniReader, L=Local, S=Local, C=CN",
        ).redirectErrorStream(true).start()
        proc.inputStream.bufferedReader().readText()
        proc.waitFor() == 0 && keystoreFile.exists()
    }.getOrDefault(false)
}

android {
    namespace = "com.omnireader.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.omnireader.app"
        minSdk = 31
        targetSdk = 35
        versionCode = 10200
        versionName = "1.2.0"
    }

    val extStoreFile = resolveSigningProp("OMNI_STORE_FILE", "OMNI_STORE_FILE")
    val extStorePassword = resolveSigningProp("OMNI_STORE_PASSWORD", "OMNI_STORE_PASSWORD")
    val extKeyAlias = resolveSigningProp("OMNI_KEY_ALIAS", "OMNI_KEY_ALIAS")
    val extKeyPassword = resolveSigningProp("OMNI_KEY_PASSWORD", "OMNI_KEY_PASSWORD")

    val localKeystoreFile = rootProject.file("keystore/local-release.jks")
    val localPass = "omnireader-local-pass"
    val localAlias = "omnireader-local"

    val hasExternalKeystore = !extStoreFile.isNullOrBlank() &&
        !extStorePassword.isNullOrBlank() &&
        !extKeyAlias.isNullOrBlank() &&
        !extKeyPassword.isNullOrBlank() &&
        file(extStoreFile).exists()

    val hasLocalKeystore = !hasExternalKeystore &&
        ensureLocalReleaseKeystore(localKeystoreFile, localPass, localAlias, localPass)

    signingConfigs {
        if (hasExternalKeystore) {
            create("release") {
                storeFile = file(extStoreFile!!)
                storePassword = extStorePassword
                keyAlias = extKeyAlias
                keyPassword = extKeyPassword
                enableV1Signing = true
                enableV2Signing = true
            }
        } else if (hasLocalKeystore) {
            create("release") {
                storeFile = localKeystoreFile
                storePassword = localPass
                keyAlias = localAlias
                keyPassword = localPass
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    val buildUnsignedRelease = (project.findProperty("OMNI_UNSIGNED")?.toString()?.equals("true", ignoreCase = true) == true) ||
        (System.getenv("OMNI_UNSIGNED")?.equals("true", ignoreCase = true) == true)

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = when {
                buildUnsignedRelease -> null
                hasExternalKeystore || hasLocalKeystore -> signingConfigs.getByName("release")
                else -> signingConfigs.getByName("debug")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    implementation(project(":core-model"))
    implementation(project(":core-sync"))
    implementation(project(":engine-reader"))
    implementation(project(":feature-ui"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.fragment.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material3.window.size)

    testImplementation(libs.junit)
}
