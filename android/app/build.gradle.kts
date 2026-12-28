plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from env vars only (never from files in the repo).
val signingEnv = listOf(
    "ANDROID_KEYSTORE_PATH",
    "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_ALIAS",
    "ANDROID_KEY_PASSWORD",
).associateWith { System.getenv(it) }
val hasReleaseSigning = signingEnv.values.all { !it.isNullOrEmpty() }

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

    if (hasReleaseSigning) {
        signingConfigs {
            create("release") {
                storeFile = file(signingEnv.getValue("ANDROID_KEYSTORE_PATH")!!)
                storePassword = signingEnv.getValue("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = signingEnv.getValue("ANDROID_KEY_ALIAS")
                keyPassword = signingEnv.getValue("ANDROID_KEY_PASSWORD")
            }
        }
    }

    androidResources {
        // MediaPipe maps the model from the APK.
        noCompress += "task"
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Local `flutter run --release` keeps working with the debug key;
                // CI stops below.
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

// CI never packages a release with the debug key. Checked once the tasks are
// known, so that CI can run the unit tests without the signing secrets.
if (System.getenv("CI") == "true" && !hasReleaseSigning) {
    gradle.taskGraph.whenReady {
        val packages = Regex("(validateSigning|package|sign|assemble|bundle)Release.*")
        if (allTasks.any { it.project == project && packages.matches(it.name) }) {
            throw GradleException("Release signing env missing")
        }
    }
}

// Releases are arm64 only; the libraries bring the other ABIs along.
androidComponents.onVariants(androidComponents.selector().withBuildType("release")) {
    it.packaging.jniLibs.excludes.addAll(
        "lib/armeabi-v7a/**",
        "lib/x86/**",
        "lib/x86_64/**",
    )
}

dependencies {
    // The version is part of the consent notice; a change needs a new notice.
    implementation("com.google.mediapipe:tasks-vision:1.5.0") {
        // Not used by the cutout; they bring components and permissions.
        exclude(group = "com.google.android.datatransport")
        exclude(group = "com.google.android.play")
        exclude(group = "androidx.work")
    }
    testImplementation("junit:junit:4.13.2")
}
