plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.risk_drive"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.risk_drive"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing: create android/key.properties (already git-ignored) with
    //   storePassword=...  keyPassword=...  keyAlias=...  storeFile=C:/path/to/upload-keystore.jks
    // Without that file the release build falls back to the debug key (fine for `flutter run --release`).
    val keyProps = java.util.Properties().apply {
        val f = rootProject.file("key.properties")
        if (f.exists()) f.inputStream().use { load(it) }
    }
    signingConfigs {
        if (keyProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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

// ADDED: TensorFlow Lite (runs the AI model) + Activity Recognition (IN_VEHICLE)
dependencies {
    // LiteRT = the renamed TensorFlow Lite runtime (same org.tensorflow.lite.Interpreter API, so no code
    // change). tensorflow-lite:2.16.1 is old and not built for 16 KB page-size devices (Android 15+),
    // which Google Play requires for new releases. Run a full build + a model test after this change.
    implementation("com.google.ai.edge.litert:litert:1.4.0")
    implementation("com.google.android.gms:play-services-location:21.3.0")
}
