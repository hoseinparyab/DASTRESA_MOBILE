import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.isFile) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun signingValue(propertyKey: String, envKey: String): String? {
    val fromEnv = System.getenv(envKey)?.trim()
    if (!fromEnv.isNullOrEmpty()) return fromEnv
    val fromProps = keystoreProperties.getProperty(propertyKey)?.trim()
    return if (fromProps.isNullOrEmpty()) null else fromProps
}

val releaseStoreFilePath = signingValue("storeFile", "DASTRESA_KEYSTORE_PATH")
val releaseStorePassword = signingValue("storePassword", "DASTRESA_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingValue("keyAlias", "DASTRESA_KEY_ALIAS")
val releaseKeyPassword = signingValue("keyPassword", "DASTRESA_KEY_PASSWORD")

val resolvedReleaseStoreFile = releaseStoreFilePath?.let { path ->
    val direct = file(path)
    if (direct.isFile) direct else rootProject.file(path)
}
val hasReleaseSigning =
    resolvedReleaseStoreFile != null &&
        resolvedReleaseStoreFile.isFile &&
        !releaseStorePassword.isNullOrEmpty() &&
        !releaseKeyAlias.isNullOrEmpty() &&
        !releaseKeyPassword.isNullOrEmpty()

android {
    namespace = "ir.dastresa.dastresa_mobile"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ir.dastresa.dastresa_mobile"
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
    }

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = resolvedReleaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any { task ->
        task.name.contains("Release", ignoreCase = true)
    }
    if (buildingRelease) {
        if (!hasReleaseSigning) {
            throw GradleException(
                "Missing Android release signing configuration. Create android/key.properties " +
                    "(see android/key.properties.example) and keystore, or set DASTRESA_KEYSTORE_* env vars.",
            )
        }
        val dartObfuscated = project.findProperty("dart-obfuscation")?.toString()?.toBoolean() == true
        val splitDebugInfo = project.findProperty("split-debug-info")?.toString()?.trim()
        if (!dartObfuscated || splitDebugInfo.isNullOrEmpty()) {
            logger.warn(
                "WARNING: Building release without Dart --obfuscate / --split-debug-info. " +
                    "Use tool/build_release.ps1 for production store builds.",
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
