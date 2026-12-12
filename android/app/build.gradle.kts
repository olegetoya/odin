import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigningFile = rootProject.file("key.properties")
val releaseSigningProperties = Properties()
if (releaseSigningFile.isFile) {
    releaseSigningFile.reader(Charsets.UTF_8).use { releaseSigningProperties.load(it) }
}
val releaseStoreFile = releaseSigningProperties.getProperty("storeFile")
    ?.takeIf { it.isNotBlank() }
    ?.let { rootProject.file(it) }
val missingReleaseSigningProperties = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .filter { releaseSigningProperties.getProperty(it).isNullOrBlank() }

android {
    namespace = "app.odin.odin"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.odin.odin"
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

    buildFeatures {
        resValues = true
    }

    flavorDimensions += "environment"
    signingConfigs {
        create("productionRelease") {
            storeFile = releaseStoreFile
            storePassword = releaseSigningProperties.getProperty("storePassword")
            keyAlias = releaseSigningProperties.getProperty("keyAlias")
            keyPassword = releaseSigningProperties.getProperty("keyPassword")
            storeType = "JKS"
        }
    }

    // Debug and profile use the build type's debug signing; release uses the flavor.
    productFlavors {
        create("development") {
            dimension = "environment"
            applicationIdSuffix = ".dev"
            resValue("string", "app_name", "ODIN Dev")
            signingConfig = signingConfigs.getByName("debug")
        }
        create("production") {
            dimension = "environment"
            resValue("string", "app_name", "ODIN")
            if (missingReleaseSigningProperties.isEmpty()) {
                signingConfig = signingConfigs.getByName("productionRelease")
            }
        }
    }
}

val validateProductionReleaseKeystore = tasks.register("validateProductionReleaseKeystore") {
    doLast {
        check(missingReleaseSigningProperties.isEmpty()) {
            "Configure android/key.properties for Production Release. Missing: " +
                missingReleaseSigningProperties.joinToString() + ". See docs/android-release.md."
        }
        check(releaseStoreFile?.isFile == true) {
            "Production Release keystore is missing. Check storeFile in android/key.properties."
        }
    }
}

tasks.configureEach {
    if (name == "preProductionReleaseBuild") {
        dependsOn(validateProductionReleaseKeystore)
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
