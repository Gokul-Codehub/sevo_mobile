import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")

    // Google Services plugin for Firebase
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")

    // The Flutter Gradle Plugin must be applied after Android and Kotlin plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.caldim.sevo_customer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (Task C, 2026-09-19): its
        // AAR declares android.desugar.min_sdk_version / requires core
        // library desugaring, and the build fails at
        // `checkDebugAarMetadata` without this enabled.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.caldim.sevo_customer"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["MAPS_API_KEY"] = (project.findProperty("MAPS_API_KEY") as? String) ?: "AIzaSyC-7JjgSXDrqNF1BMMnlvKtgRPS6_98uP8"
    }

    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as? String
            keyPassword = keystoreProperties["keyPassword"] as? String
            storeFile = (keystoreProperties["storeFile"] as? String)?.let { rootProject.file(it) }
            storePassword = keystoreProperties["storePassword"] as? String
        }
    }

    buildTypes {
        release {
            // Without key.properties only the test key is available; the check at the end of this file then stops a
            // release build instead of quietly making one that Play Store refuses.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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

dependencies {
    // Pulls in java.time / java.util.function etc. on API levels below 26 —
    // required alongside isCoreLibraryDesugaringEnabled above.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// A release build signed with the test key cannot be uploaded to Play Store or update the installed app.
// To make one on purpose (speed test on your own phone):
//   flutter build apk --release --android-project-arg=allowDebugSigning=true
gradle.taskGraph.whenReady {
    val release = allTasks.any { it.project == project && it.name in setOf("assembleRelease", "bundleRelease", "packageRelease", "packageReleaseBundle") }
    if (release && !rootProject.file("key.properties").exists() && !project.hasProperty("allowDebugSigning")) {
        throw GradleException(
            "This release build has no signing key: android/key.properties is missing on this computer. " +
                "Copy it (and the keystore file it names) from the computer that makes the Play Store builds."
        )
    }
}
