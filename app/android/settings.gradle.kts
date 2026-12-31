// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

pluginManagement {
    val flutterSdkPath =
        run {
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
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    // Python inside the app, for the WorldLiveTV component (MIT license).
    id("com.chaquo.python") version "17.2.0" apply false
}

// If libmpv has already been downloaded into third_party/ (tools/deps.sh), it is put where
// media_kit looks for it; otherwise media_kit downloads it.
val libmpv = file("../../third_party/media_kit/android/v1.1.7")
val libmpvCache = file("../build/media_kit_libs_android_video/v1.1.7")
libmpv.listFiles()?.filter { it.extension == "jar" }?.forEach { jar ->
    val copy = File(libmpvCache, jar.name)
    if (copy.length() != jar.length()) jar.copyTo(copy, overwrite = true)
}

include(":app")
