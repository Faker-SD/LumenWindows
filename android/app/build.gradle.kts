import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Vesper's one release key: android/vesper-release.jks and android/key.properties,
// never committed (see docs/TV.md, Signing). Without them a release build falls
// back to this computer's debug key, which must never go to anyone, and says so.
val keyFile = rootProject.file("key.properties")
val key = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }
val hasKey = keyFile.exists() && rootProject.file(key.getProperty("storeFile") ?: "vesper-release.jks").exists()
if (!hasKey) logger.warn("Vesper: no release key in android/ (key.properties + vesper-release.jks). This APK is signed with the debug key: fine for your own box, never for sharing.")

android {
    namespace = "com.vesperplayer.vesper"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.vesperplayer.vesper"
        // Android 7, which is Fire OS 6 and newer (docs/TV.md).
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasKey) {
            create("vesper") {
                storeFile = rootProject.file(key.getProperty("storeFile") ?: "vesper-release.jks")
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias") ?: "vesper"
                keyPassword = key.getProperty("keyPassword") ?: key.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasKey) "vesper" else "debug")
        }
    }

    packaging {
        // mpv and its libraries come from media_kit; keep them uncompressed and whole.
        jniLibs.useLegacyPackaging = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // FileProvider, for handing an update to Android's installer.
    implementation("androidx.core:core-ktx:1.13.1")
}

flutter {
    source = "../.."
}
