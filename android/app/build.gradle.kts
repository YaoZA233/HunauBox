import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyPropertiesFile = rootProject.file("key.properties")
val releaseKeyProperties = Properties().apply {
    val propertiesFile = releaseKeyPropertiesFile
    if (propertiesFile.isFile) {
        propertiesFile.inputStream().use { load(it) }
    }
}
val releaseStorePath = releaseKeyProperties.getProperty("storeFile")?.trim()
val releaseStoreFile = releaseStorePath
    ?.takeIf { it.isNotEmpty() }
    ?.let { rootProject.file(it) }
val releaseSigningValuesMissing = listOf(
    "storeFile",
    "storePassword",
    "keyAlias",
    "keyPassword",
).filter { releaseKeyProperties.getProperty(it)?.isBlank() != false }
val releaseBuildRequested = gradle.startParameter.taskNames.any { taskName ->
    taskName.substringAfterLast(':').contains("release", ignoreCase = true)
}

if (releaseBuildRequested &&
    (releaseSigningValuesMissing.isNotEmpty() || releaseStoreFile?.isFile != true)
) {
    val missingValues = releaseSigningValuesMissing.joinToString().ifEmpty { "keystore file" }
    throw GradleException(
        "Release signing is not configured (missing or invalid: $missingValues). " +
            "Copy android/key.properties.example to android/key.properties, fill in " +
            "the existing release keystore details, and make sure storeFile points to " +
            "an existing file. Use the same keystore that signed previous releases.",
    )
}

android {
    namespace = "com.example.smart_hunan_agri"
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.smart_hunan_agri"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (releaseStoreFile != null) storeFile = releaseStoreFile
            storePassword = releaseKeyProperties.getProperty("storePassword")
            keyAlias = releaseKeyProperties.getProperty("keyAlias")
            keyPassword = releaseKeyProperties.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            // Release builds must use the owner's stable private key. Never fall back to debug.
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
