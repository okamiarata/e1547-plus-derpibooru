plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("keys/key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "net.e1547"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "net.e1547"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystoreProperties.containsKey("storeFile")) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            } else {
                initWith(getByName("debug"))
            }
        }
        // Fork builds: a single stable debug key so every fork APK shares
        // one signature and installs over the previous one. CI writes the
        // keystore to keys/fork-debug.keystore from the FORK_DEBUG_KEYSTORE
        // repo secret (see .github/workflows/philomena-*.yml). Without
        // that file this falls back to the generated debug key, exactly
        // like before — so local dev builds are unaffected. Note: the
        // profile build does NOT pick up ~/.android/debug.keystore even
        // when it holds our key (verified 2026-12-01: the file was ours
        // before and after the build, yet the APK came out signed with a
        // fresh key), which is why the key is wired in here explicitly.
        create("fork") {
            val forkKeystore = rootProject.file("keys/fork-debug.keystore")
            if (forkKeystore.exists()) {
                storeFile = forkKeystore
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
            } else {
                initWith(getByName("debug"))
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
        debug {
            applicationIdSuffix = ".debug"
        }
        // The profile build type is created by the Flutter Gradle plugin
        // (initWith debug). Point it at the fork key explicitly; the
        // debug config alone does not make the build use our keystore.
        getByName("profile") {
            signingConfig = signingConfigs.getByName("fork")
        }
    }

    // Splits and AAB builds are mutually exclusive in AGP 8 (the bundle
    // task chokes on per-ABI shrunk-resources outputs). Enable splits
    // only when the gradle invocation is building APKs, not bundles.
    // See https://issuetracker.google.com/402800800
    val buildingBundle = gradle.startParameter.taskNames.any {
        it.contains("bundle", ignoreCase = true)
    }
    splits {
        abi {
            isEnable = !buildingBundle
            reset()
            include("arm64-v8a", "armeabi-v7a")
            isUniversalApk = true
        }
    }

    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // §653 optional Muzei still-image provider.
    implementation("com.google.android.apps.muzei:muzei-api:3.4.2")
}
