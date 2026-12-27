import java.io.FileInputStream
import java.util.Properties

// The release key's details, kept OUT of the repository (HIPAA risk
// analysis R6: a release signed with the debug key, whose key is public in
// every Android SDK, can be replaced on a phone by anyone's build).
// android/key.properties is gitignored and holds storeFile, storePassword,
// keyAlias and keyPassword; the keystore itself lives outside the checkout.
// Scarab is installed from the APK, not only from a store that would refuse
// a debug-signed upload, so a release or profile build with no key FAILS
// rather than falling back to the debug key (profile, because Flutter makes
// it from the debug build type, debug key included: FlutterPlugin.kt,
// initWith(debugBuildType)). Debug builds and tests need no key. The same
// rule, by the same method, as fhirant #174.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}
val keyNames = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val hasReleaseKey = keyNames.all { !keystoreProperties.getProperty(it).isNullOrBlank() }

plugins {
    id("com.android.application")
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
        // The device tests (integration_test/, run by
        // tool/device_tests/run_pair.sh): androidx's runner, as read in the
        // Flutter SDK's packages/integration_test/README.md (Flutter 3.50.4).
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        create("release") {
            if (hasReleaseKey) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseKey) signingConfig = signingConfigs.getByName("release")
        }
    }
}

// Flutter adds the profile build type itself; this runs once it exists.
android.buildTypes.matching { it.name == "profile" }.configureEach {
    signingConfig = if (hasReleaseKey) android.signingConfigs.getByName("release") else null
}

// Stops a release or profile build that would be signed without the key,
// when it is packaged: configuring the project (tool/android_release_lock.sh,
// tests) still works without it.
val requireReleaseKey = tasks.register("requireReleaseKey") {
    val keyFile = keystorePropertiesFile
    val ready = hasReleaseKey
    doLast {
        if (!ready) {
            throw GradleException(
                "No release key: ${keyFile.path} is missing or lacks one of " +
                    "${keyNames.joinToString()}. A release or profile build is " +
                    "never signed with the debug key (HIPAA risk R6).",
            )
        }
    }
}
// packageX writes the APK and signXBundle signs the app bundle; either would
// ship the build.
tasks.matching {
    it.name in setOf(
        "packageRelease", "signReleaseBundle", "packageProfile", "signProfileBundle",
    )
}.configureEach { dependsOn(requireReleaseKey) }

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.biometric:biometric:1.1.0")
    // The device tests' runner, as the Flutter SDK's
    // packages/integration_test/README.md asks, at the versions its own
    // android/build.gradle.kts gives (runner 1.3.0, espresso-core 3.3.0;
    // Flutter 3.50.4), which the app's debug build already resolves: a
    // different version is refused.
    androidTestImplementation("androidx.test:runner:1.3.0")
    androidTestImplementation("androidx.test.espresso:espresso-core:3.3.0")
}

