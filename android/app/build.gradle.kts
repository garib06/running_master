import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
var hasReleaseSigning = keystorePropertiesFile.exists()
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use(keystoreProperties::load)
    val storeFilePath = keystoreProperties.getProperty("storeFile")
    val storeFile = storeFilePath?.let { path ->
        file(path).takeIf { it.exists() } ?: rootProject.file(path)
    }
    // The copied Flappy Bird release credentials are not valid for this app.
    // Never allow those ignored local files to sign Running Master releases.
    hasReleaseSigning = hasReleaseSigning &&
        keystoreProperties.getProperty("keyAlias") != "flappybird" &&
        storeFile?.name != "upload-keystore.jks"
}

android {
    namespace = "com.running.master"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.running.master"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storePassword = keystoreProperties.getProperty("storePassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { path ->
                // key.properties lives in android/, while Gradle's file() here is
                // relative to android/app/. Support either common path convention.
                file(path).takeIf { it.exists() } ?: rootProject.file(path)
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release")
        }
    }
}

tasks.configureEach {
    if (name.startsWith("assembleRelease") || name.startsWith("bundleRelease")) {
        doFirst {
            if (!hasReleaseSigning) {
                throw GradleException("Release signing is not configured. Add new credentials to android/key.properties and provide a new matching keystore before building a release.")
            }
        }
    }
}

dependencies {
    // Keep these versions aligned with secmtp_sdk's Android compileOnly deps.
    implementation("com.anythink.sdk:core-tpn:6.6.41")
    implementation("com.anythink.sdk:debugger-ui-tpn:1.1.6")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
