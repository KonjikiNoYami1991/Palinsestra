// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Due APK dallo stesso codice, da installare uno per dispositivo (stesso
// identificativo: passando dall'uno all'altro liste e preferenze restano).
// Il confine è Android 10: da lì Flutter usa il suo motore grafico nuovo e la
// WebView di sistema (canali protetti) riceve ancora aggiornamenti.
val standardMinSdk = 29 // Android 10
val legacyMinSdk = 26 // Android 8.0

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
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
    }

    // Il nome arriva a Dart come `appFlavor` (vedi lib/src/device_class.dart).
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

    buildTypes {
        release {
            // Per uso personale basta la chiave di prova del computer che compila.
            // Attenzione: un aggiornamento va compilato con la stessa chiave.
            signingConfig = signingConfigs.getByName("debug")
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
