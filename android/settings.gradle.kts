// ============================================================
// FILE: android/settings.gradle.kts
// ============================================================

pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        file("local.properties").inputStream().use { properties.load(it) }
        val flutterSdkPath = properties.getProperty("flutter.sdk")
        require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
        flutterSdkPath
    }
    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.9.1" apply false
    id("org.jetbrains.kotlin.android") version "2.3.10" apply false
    // START: FlutterFire Configuration
    // Versions bumped: google-services 4.3.15 -> 4.4.2 (matches Firebase BoM 33+)
    //                  firebase-crashlytics 2.8.1 -> 3.0.2 (AGP 8 / Java 17 compatible)
    id("com.google.gms.google-services") version "4.4.2" apply false
    id("com.google.firebase.crashlytics") version "3.0.2" apply false
    // END: FlutterFire Configuration
}

include(":app")
