plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseStorePath = System.getenv("CLINIT_ANDROID_KEYSTORE_PATH")
val releaseStorePassword = System.getenv("CLINIT_ANDROID_STORE_PASSWORD")
val releaseKeyAlias = System.getenv("CLINIT_ANDROID_KEY_ALIAS")
val releaseKeyPassword = System.getenv("CLINIT_ANDROID_KEY_PASSWORD")
val requireProductionSigning = System.getenv("CLINIT_REQUIRE_PRODUCTION_SIGNING") == "true"
val releaseSigningValues = listOf(
    releaseStorePath,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword,
)
val hasAnyReleaseSigningValue = releaseSigningValues.any { !it.isNullOrBlank() }
val hasCompleteReleaseSigning = releaseSigningValues.all { !it.isNullOrBlank() }

if (hasAnyReleaseSigningValue && !hasCompleteReleaseSigning) {
    throw GradleException(
        "Android release signing configuration is incomplete. " +
            "Provide CLINIT_ANDROID_KEYSTORE_PATH, CLINIT_ANDROID_STORE_PASSWORD, " +
            "CLINIT_ANDROID_KEY_ALIAS, and CLINIT_ANDROID_KEY_PASSWORD together."
    )
}

if (requireProductionSigning && !hasCompleteReleaseSigning) {
    throw GradleException(
        "Production signing is required, but external Android signing credentials are missing."
    )
}

android {
    namespace = "com.clinit.clinit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.clinit.clinit"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasCompleteReleaseSigning) {
            create("productionRelease") {
                storeFile = file(releaseStorePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // An unsigned release is allowed for local compilation checks only.
            // Production workflows set CLINIT_REQUIRE_PRODUCTION_SIGNING=true and
            // provide the four signing values from protected secrets.
            if (hasCompleteReleaseSigning) {
                signingConfig = signingConfigs.getByName("productionRelease")
            }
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
