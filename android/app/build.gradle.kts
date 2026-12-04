import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

val keystoreProperties = Properties()

// key.properties is located in D:/projects/Offro/
val keystorePropertiesFile = rootProject.rootDir.parentFile.resolve("key.properties")

if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Google Maps (Android) key for the store location picker. Never committed: it comes from the GOOGLE_MAPS_ANDROID_API_KEY environment
// variable (CI) or from android/local.properties (git-ignored) on a developer machine. Empty = the app still builds and runs, the map
// just shows no tiles. Restrict the key in Google Cloud to "Maps SDK for Android" + package com.offro.app + the app's SHA-1.
val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    FileInputStream(localPropertiesFile).use { localProperties.load(it) }
}
val googleMapsAndroidKey: String =
    System.getenv("GOOGLE_MAPS_ANDROID_API_KEY")
        ?: localProperties.getProperty("GOOGLE_MAPS_ANDROID_API_KEY")
        ?: ""

android {

    namespace = "com.offro.app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.offro.app"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        manifestPlaceholders["GOOGLE_MAPS_ANDROID_API_KEY"] = googleMapsAndroidKey
    }

    signingConfigs {

        create("release") {

            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storePassword = keystoreProperties["storePassword"] as String

            // upload-keystore.jks is also in D:/projects/Offro/
            storeFile = rootProject.rootDir.parentFile.resolve(
                keystoreProperties["storeFile"] as String
            )
        }
    }

    buildTypes {

        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }

        getByName("debug") {
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

// Kotlin 2.3: `kotlinOptions { jvmTarget = "17" }` was removed; this is its compilerOptions equivalent (Java 17 bytecode, as before).
kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.multidex:multidex:2.0.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}