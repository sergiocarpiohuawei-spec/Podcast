plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "es.podcarp.app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "es.podcarp.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 31 // Android 12
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Clave de firma fija (como en CarpioTV): todas las versiones se firman igual,
    // así las actualizaciones se instalan encima sin desinstalar.
    signingConfigs {
        create("podcarp") {
            storeFile = file("podcarp.keystore")
            storePassword = "podcarp"
            keyAlias = "podcarp"
            keyPassword = "podcarp"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("podcarp")
        }
        debug {
            signingConfig = signingConfigs.getByName("podcarp")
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
    // Para que el widget controle el reproductor (MediaControllerCompat)
    implementation("androidx.media:media:1.7.0")
}
