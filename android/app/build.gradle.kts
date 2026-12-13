import java.io.FileInputStream
import java.util.Properties

// The release key's details, kept OUT of the repository (HIPAA risk
// analysis R6: a release signed with the debug key, whose key is public in
// every Android SDK, can be replaced on a phone by anyone's build).
// android/key.properties is gitignored and holds storeFile, storePassword,
// keyAlias and keyPassword; the keystore itself lives outside the checkout.
// Scarab is installed from the APK, not only from a store that would refuse
// a debug-signed upload, so a release build with no key FAILS rather than
// falling back to the debug key. Debug builds and tests need no key.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.fhirfli.scarab"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.fhirfli.scarab"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 30: the phone's screen lock can confirm a single key use
        // (BiometricPrompt CryptoObject with DEVICE_CREDENTIAL), the vault's
        // design (KeyVault.kt).
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// Refuse before anything is built: a release task with no key.
gradle.taskGraph.whenReady {
    val release = allTasks.any {
        it.project == project && it.name.contains("Release") &&
            (it.name.startsWith("assemble") || it.name.startsWith("bundle") ||
                it.name.startsWith("package") || it.name.startsWith("install"))
    }
    if (release && !keystorePropertiesFile.exists()) {
        throw GradleException(
            "No release key: android/key.properties is missing. A release " +
                "build is never signed with the debug key (HIPAA risk R6). " +
                "Build debug, or put key.properties in place (storeFile, " +
                "storePassword, keyAlias, keyPassword)."
        )
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.biometric:biometric:1.1.0")
}
