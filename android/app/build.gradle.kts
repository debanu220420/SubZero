plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val distribution = System.getenv("FLUX_DISTRIBUTION") == "1"
val packed = System.getenv("FLUX_PACK") == "1"
require(!distribution || packed) { "Use scripts/build-bundle.ps1 for distribution" }
android {
    if (packed) {
        assetPacks += setOf(":qwen")
        sourceSets.getByName("main").assets.setSrcDirs(listOf("packBase"))
        require(file("../qwen/src/main/assets/models/qwen2.5-0.5b-instruct-q4_k_m.gguf").isFile)
    }
    if (distribution) {
        signingConfigs.create("upload") {
            storeFile = file(requireNotNull(System.getenv("FLUX_KEYSTORE")))
            storePassword = requireNotNull(System.getenv("FLUX_STORE_PASSWORD"))
            keyAlias = requireNotNull(System.getenv("FLUX_KEY_ALIAS"))
            keyPassword = requireNotNull(System.getenv("FLUX_KEY_PASSWORD"))
            require(storeFile!!.isFile && storeFile!!.name != "debug.keystore" && keyAlias != "androiddebugkey")
        }
    }
    namespace = "com.fluxai.flux_ai"
    compileSdk = 37
    ndkVersion = "29.0.14206865"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.fluxai.flux_ai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 37
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (findProperty("split-per-abi") != "true") {
            ndk { abiFilters.add("arm64-v8a") }
        }
    }

    androidResources { noCompress += "gguf" }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (distribution) "upload" else "debug")
            proguardFiles("proguard-rules.pro")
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

