plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.staler2019.epud_image_extractor"
    compileSdk = 36 // Set to Android 15 (API level 35)
    ndkVersion = "27.0.12077973" // Updated NDK version for plugin compatibility

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.staler2019.epud_image_extractor"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 35 // Set to Android 15 (API level 35)
        // versionCode is derived from versionName (pubspec `X.Y.Z`) so every
        // release is strictly larger than the previous one: major*10000 + minor*100 + patch.
        val semver = Regex("""^(\d+)\.(\d+)\.(\d+)$""").matchEntire(flutter.versionName)
            ?: throw GradleException("versionName must be X.Y.Z, got '${flutter.versionName}'")
        val (major, minor, patch) = semver.destructured.toList().map { it.toInt() }
        if (minor >= 100 || patch >= 100) {
            throw GradleException("minor and patch must be < 100, got '${flutter.versionName}'")
        }
        versionCode = major * 10000 + minor * 100 + patch
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
