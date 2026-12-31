// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import java.util.Properties

// Two APKs from the same code, one to install per device (same identifier: moving from one to the
// other keeps lists and preferences). The dividing line is Android 10: from there on Flutter uses
// its new graphics engine and the system WebView (protected channels) still gets updates.
val standardMinSdk = 29 // Android 10
val legacyMinSdk = 26 // Android 8.0

// Stable signing key, always outside the repository: PALINSESTRA_ANDROID_KEY is the path of a
// key.properties file (storeFile relative to that file, storePassword, keyAlias, keyPassword).
// Without it, this computer's debug key is used.
val signingFile = System.getenv("PALINSESTRA_ANDROID_KEY")?.takeIf { it.isNotEmpty() }?.let { File(it) }
val signingProperties =
    signingFile?.let { file -> Properties().apply { file.inputStream().use { load(it) } } }

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.chaquo.python")
}

// Python inside the app (Chaquopy): it runs the WorldLiveTV component, which cannot be a separate
// program on Android. 3.11 is the last version Chaquopy also offers for 32 bit (Fire TV, old TVs).
// The addon is NOT in the APK: it is downloaded from its authors on first use. The component's code
// (sidecar/wltv_resolver) is copied by tools/android.sh into build/wltv/python; without it, only
// WorldLiveTV is missing. Building requires Python 3.11 on the computer.
chaquopy {
    defaultConfig {
        version = "3.11"
        pip {
            // Pinned versions: they do not change on their own when rebuilding.
            install("requests==2.34.2")
            install("urllib3==2.8.1")
            install("idna==3.22")
            install("charset_normalizer==3.5.3")
            install("certifi==2026.11.20")
        }
        // The addon looks for the Kodi imitation as real files; requests, for its certificates.
        extractPackages("wltv_resolver", "certifi")
        pyc {
            src = false
        }
    }
    sourceSets {
        getByName("main") {
            srcDir("../../build/wltv/python")
        }
    }
}

android {
    namespace = "org.palinsestra.palinsestra"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "org.palinsestra.palinsestra"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = legacyMinSdk
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // The same processors as the APKs (tools/android.sh): Chaquopy wants them listed here.
        // Flutter also adds x86_64: its Python would be 2 useless MB.
        ndk {
            abiFilters.clear()
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
        }
    }

    // The name reaches Dart as `appFlavor` (see lib/src/device_class.dart).
    flavorDimensions += "android"
    productFlavors {
        create("standard") {
            dimension = "android"
            isDefault = true
            minSdk = standardMinSdk
        }
        create("legacy") {
            dimension = "android"
            minSdk = legacyMinSdk
            versionNameSuffix = "-android8"
        }
    }

    signingConfigs {
        if (signingFile != null && signingProperties != null) {
            create("stable") {
                storeFile = signingFile.absoluteFile.resolveSibling(signingProperties.getProperty("storeFile"))
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Careful: an update must be signed with the same key as before.
            signingConfig = signingConfigs.findByName("stable") ?: signingConfigs.getByName("debug")
        }
    }
}

// media_kit also brings the x86_64 libraries along: when not building for that processor they would
// be left alone and the app would not start there (besides the extra weight).
val targetPlatforms = providers.gradleProperty("target-platform").orNull
if (targetPlatforms != null && "android-x64" !in targetPlatforms.split(',')) {
    android.packaging.jniLibs.excludes += "lib/x86_64/**"
}

// The VPN component (vpn/, in Go) is a program, not a library. From Android 10 on, only programs in
// the native library folder can be started, and only if the system extracts them at install time:
// hence the `lib….so` name and `useLegacyPackaging`. tools/android.sh builds it; without it, only
// the VPN is missing.
android.sourceSets.getByName("main").jniLibs.srcDir("../../build/vpn/jniLibs")
android.packaging.jniLibs {
    useLegacyPackaging = true
    keepDebugSymbols += "**/libpalinsestra_vpn.so"
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
