import java.io.FileInputStream
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.isFile) {
        FileInputStream(keystorePropertiesFile).use(::load)
    }
}
// Relative paths are resolved from android/, where key.properties lives.
val releaseStore = keystoreProperties.getProperty("storeFile")
    ?.takeIf { it.isNotBlank() }
    ?.let { rootProject.file(it).canonicalFile }
val legacyKeystoreSha256 = "58e48ceaca49f0a46b107ea0469ab648e88cb97da0386f1eeB2ba54726e9e2ae".lowercase()
val signingError = when {
    !keystorePropertiesFile.isFile -> "Missing android/key.properties."
    listOf("storeFile", "storePassword", "keyAlias", "keyPassword").any {
        keystoreProperties.getProperty(it).isNullOrBlank()
    } -> "Set storeFile, storePassword, keyAlias, and keyPassword in android/key.properties."
    releaseStore?.isFile != true -> "No keystore found at the storeFile path in android/key.properties."
    keystoreProperties.getProperty("keyAlias").trim().equals("flappybird", ignoreCase = true) ||
        MessageDigest.getInstance("SHA-256").digest(releaseStore.readBytes())
            .joinToString("") { "%02x".format(it) } == legacyKeystoreSha256 ->
        "The configured keystore is blocked for Run & Raid. Select the app's own upload key."
    else -> null
}
val hasReleaseSigning = signingError == null

android {
    namespace = "com.game.spacegame"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.game.spacegame"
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
            storeFile = releaseStore
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release")
        }
    }
}

tasks.configureEach {
    if (name == "preReleaseBuild") {
        doFirst {
            signingError?.let { throw GradleException("Release signing: $it") }
        }
    }
}

repositories {
    flatDir {
        dirs("libs")
    }
}

dependencies {
    // TopOn runtime for the existing secmtp_sdk Flutter bridge.
    implementation("com.anythink.sdk:core-tpn:6.6.62")
    implementation("com.anythink.sdk:debugger-ui-tpn:1.1.6")
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("androidx.browser:browser:1.4.0")

    // Mintegral
    implementation("com.anythink.sdk:adapter-tpn-mintegral:17.2.21.1.2")
    implementation("com.mbridge.msdk.oversea:mbridge_android_sdk:17.2.21")
    implementation("androidx.recyclerview:recyclerview:1.1.0")

    // Meta Audience Network
    implementation("com.anythink.sdk:adapter-tpn-facebook:6.22.1.1.0")
    implementation("com.facebook.android:audience-network-sdk:6.22.1")
    implementation("androidx.annotation:annotation:1.0.0")

    // Google Mobile Ads Next-Gen
    implementation("com.anythink.sdk:adapter-tpn-gma-next-gen:1.6.0.1.1")
    implementation("com.google.android.libraries.ads.mobile.sdk:ads-mobile-sdk:1.6.0")

    // Unity Ads
    implementation("com.anythink.sdk:adapter-tpn-unityads:4.21.0.1.1")
    implementation("com.unity3d.ads:unity-ads:4.21.0")

    // Vungle
    implementation("com.anythink.sdk:adapter-tpn-vungle:7.8.0.1.0")
    implementation("com.vungle:vungle-ads:7.8.0")
    implementation("com.google.android.gms:play-services-basement:18.1.0")
    implementation("com.google.android.gms:play-services-ads-identifier:18.0.1")

    // TopOn AdX and Tramini
    implementation("com.anythink.sdk:adapter-tpn-agt:6.5.87.1.0")
    implementation("com.aggregatortech.sdk:agt-ovsdk:6.5.87")
    implementation("com.anythink.sdk:tramini-plugin-tpn:6.6.62")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
