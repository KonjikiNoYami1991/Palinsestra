// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import java.util.Properties

// Due APK dallo stesso codice, da installare uno per dispositivo (stesso
// identificativo: passando dall'uno all'altro liste e preferenze restano).
// Il confine è Android 10: da lì Flutter usa il suo motore grafico nuovo e la
// WebView di sistema (canali protetti) riceve ancora aggiornamenti.
val standardMinSdk = 29 // Android 10
val legacyMinSdk = 26 // Android 8.0

// Chiave di firma stabile, sempre fuori dal repository: PALINSESTRA_ANDROID_KEY è il
// percorso di un key.properties (storeFile relativo a quel file, storePassword,
// keyAlias, keyPassword). Se manca si usa la chiave di prova di questo computer.
val signingFile = System.getenv("PALINSESTRA_ANDROID_KEY")?.takeIf { it.isNotEmpty() }?.let { File(it) }
val signingProperties =
    signingFile?.let { file -> Properties().apply { file.inputStream().use { load(it) } } }

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.chaquo.python")
}

// Python dentro l'app (Chaquopy): fa girare il componente di WorldLiveTV, che su
// Android non può essere un programma a parte. La 3.11 è l'ultima che Chaquopy offre
// anche a 32 bit (Fire TV, TV vecchie). L'addon NON è nell'APK: si scarica dai suoi
// autori al primo uso. Il codice del componente (sidecar/wltv_resolver) lo copia
// tools/android.sh in build/wltv/python; senza, manca solo WorldLiveTV.
// Per compilare serve Python 3.11 sul computer.
chaquopy {
    defaultConfig {
        version = "3.11"
        pip {
            // Versioni fissate: ricompilando non cambiano da sole.
            install("requests==2.34.2")
            install("urllib3==2.8.1")
            install("idna==3.22")
            install("charset_normalizer==3.5.3")
            install("certifi==2026.11.20")
        }
        // L'addon cerca l'imitazione di Kodi come file veri; requests, i certificati.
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
        // Gli stessi processori degli APK (tools/android.sh): Chaquopy vuole saperli qui.
        // Flutter ci mette anche x86_64: il suo Python sarebbero 2 MB inutili.
        ndk {
            abiFilters.clear()
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
        }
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
            // Attenzione: un aggiornamento va firmato con la stessa chiave di prima.
            signingConfig = signingConfigs.findByName("stable") ?: signingConfigs.getByName("debug")
        }
    }
}

// media_kit porta con sé anche le librerie x86_64: se non si compila per quel
// processore resterebbero da sole e l'app lì non partirebbe (oltre a pesare).
val targetPlatforms = providers.gradleProperty("target-platform").orNull
if (targetPlatforms != null && "android-x64" !in targetPlatforms.split(',')) {
    android.packaging.jniLibs.excludes += "lib/x86_64/**"
}

// Il componente della VPN (vpn/, in Go) è un programma, non una libreria. Da
// Android 10 si avviano solo programmi della cartella delle librerie native, e
// solo se il sistema le estrae all'installazione: da qui nome `lib….so` e
// `useLegacyPackaging`. Lo compila tools/android.sh; senza, manca solo la VPN.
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
