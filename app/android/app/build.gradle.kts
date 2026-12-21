import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release-Schlüssel aus android/key.properties (nicht im Repo). Ohne die
// Datei wird mit dem Debug-Schlüssel signiert (Entwicklung).
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// Test-App „meinEinkauf Dev“ (Workflow „Test-APK“ im Dev-Repo, lokal mit
// MEINEINKAUF_DEV=1): eigene App-ID neben der echten App, signiert mit dem
// Test-Schlüssel aus test-signing/ (nicht geheim, siehe README dort).
val devBuild = System.getenv("MEINEINKAUF_DEV") == "1"

android {
    namespace = "de.meineinkauf.mein_einkauf"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "de.meineinkauf.mein_einkauf"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "meinEinkauf"
        if (devBuild) {
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
            manifestPlaceholders["appLabel"] = "meinEinkauf Dev"
        }
    }

    signingConfigs {
        if (devBuild) {
            create("test") {
                keyAlias = "test"
                keyPassword = "meineinkauf-test"
                storeFile = rootProject.file("test-signing/test.jks")
                storePassword = "meineinkauf-test"
            }
        }
        if (keyProperties.isNotEmpty()) {
            create("release") {
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("test")
                ?: signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
