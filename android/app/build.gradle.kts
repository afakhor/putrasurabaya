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

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        applicationId = "com.example.iposapk"
        minSdk = 23
        // Target Android 15: menghindari peringatan Play Protect aplikasi lama.
        // Izin Bluetooth/penyimpanan mengikuti aturan scoped storage modern;
        // penanda Documents PatenGate tetap best-effort, salinan internal
        // secure storage/prefs/native adalah jalur utama saat update menimpa.
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // [PENGAMAN-OFFLINE] Sidik jari publik sertifikat permanen diisi
        // workflow dari env WCUN_CERT_SHA256. Kosong = cek tanda tangan
        // dilewati, jadi build debug sekarang tidak terkunci.
        val certSha256 = (System.getenv("WCUN_CERT_SHA256") ?: "")
            .replace(":", "").replace(" ", "").uppercase()
        buildConfigField("String", "WCUN_CERT_SHA256", "\"$certSha256\"")

        externalNativeBuild {
            cmake {
                cppFlags("-O2", "-fvisibility=hidden")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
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

            // [PENGAMAN-OFFLINE] R8 minify + shrink resources. Aturan keep
            // konservatif ada di proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {}
