group = "app.ibad_al_rahmann.drive_native_auth"
version = "1.0-SNAPSHOT"

plugins {
    id("com.android.library")
    id("kotlin-android")
}

android {
    namespace = "app.ibad_al_rahmann.drive_native_auth"
    compileSdk = flutter.compileSdkVersion

    defaultConfig {
        minSdk = flutter.minSdkVersion
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Same mechanism as the app module (kotlinOptions jvmTarget), NOT
    // kotlin { jvmToolchain(17) }: jvmToolchain makes Gradle resolve an
    // exact JDK 17 toolchain, which fails on machines whose JDK is 21
    // (e.g. Android Studio's bundled JBR 21) with "Cannot find a Java
    // installation matching languageVersion=17". kotlinOptions compiles
    // to JVM 17 bytecode with whatever JDK runs Gradle.
    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }
}

dependencies {
    // AccountManager is part of the Android framework; no extra deps.
}
