plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.android)
}

android {
    namespace = "com.airship.core.bindings"
    compileSdk = 37

    defaultConfig {
        minSdk = 26
        consumerProguardFiles("../../app/proguard-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("generated")
        }
    }
}

dependencies {
    api("net.java.dev.jna:jna:${libs.versions.jna.get()}@aar")
}
