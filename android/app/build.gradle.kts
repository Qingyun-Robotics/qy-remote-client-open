plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}
android {
    namespace = "com.example.d1_partner"
    compileSdk = 36
    ndkVersion = "28.2.13676358"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        applicationId = "com.example.d1_partner.open"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }
    packaging { jniLibs { excludes += setOf("**/armeabi-v7a/**", "**/x86/**") } }
    // Demo signing is only for local testing. Use your own key for distribution.
    buildTypes { getByName("release") { signingConfig = signingConfigs.getByName("debug") } }
}
kotlin { jvmToolchain(17) }
flutter { source = "../.." }
dependencies {
    implementation(files("libs/qyrobot-1.3.0.aar"))
    implementation("io.livekit:livekit-android:2.23.5")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20180813")
}
