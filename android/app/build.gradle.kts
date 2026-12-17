plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.iposapk"
    compileSdk = 35
    ndkVersion = "25.1.8937393"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.example.iposapk"
        minSdk = 23
        targetSdk = 33 // Diturunkan ke 33 (Android 13) agar aman dari aturan ketat Android 14/15
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // KUNCI PERMANEN (17 Des): APK release ditandatangani kunci milik Wingchun
    // yang disimpan di GitHub Secrets (kunci yang sama dengan kalkulatorwingchun),
    // supaya APK baru SELALU bisa menimpa aplikasi lama dan data tetap tersimpan.
    // Kunci & password TIDAK pernah ditulis di repo; workflow mengisi WCUN_*.
    // Kalau WCUN_KEYSTORE_PATH kosong (build lokal), tetap pakai kunci debug.
    val kunciPermanen = System.getenv("WCUN_KEYSTORE_PATH")
    signingConfigs {
        create("permanen") {
            if (!kunciPermanen.isNullOrEmpty()) {
                storeFile = file(kunciPermanen)
                storePassword = System.getenv("WCUN_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("WCUN_KEY_ALIAS")
                keyPassword = System.getenv("WCUN_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (!kunciPermanen.isNullOrEmpty())
                signingConfigs.getByName("permanen")
            else
                signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {}
