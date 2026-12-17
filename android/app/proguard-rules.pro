# [PENGAMAN-OFFLINE] Aturan R8 konservatif: aplikasi dan nama internal
# diobfuscate, tetapi kelas framework/plugin yang dipanggil lewat
# reflection/JNI dipertahankan supaya tidak crash saat runtime.
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*
-dontwarn kotlin.**
-dontwarn org.jetbrains.**
-dontwarn com.google.**
-dontwarn io.flutter.**

# Flutter embedding + generated plugin registrant.
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }

# Plugin Android yang dipakai aplikasi.
-keep class dev.fluttercommunity.plus.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.baseflow.permissionhandler.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class app.web.groons.print_bluetooth_thermal.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }

# Library platform/plugin yang banyak memakai reflection dan JNI.
# Firebase tidak diubah/dipakai untuk pengaman; aturan ini hanya menjaga
# kelas yang sudah ada agar R8 tidak membuangnya.
-keep class androidx.** { *; }
-keep class com.google.** { *; }
-keep class kotlin.** { *; }
-keep class org.jetbrains.** { *; }

# Entry point aplikasi dan jembatan JNI pengaman offline.
-keep class com.example.iposapk.MainActivity { *; }
-keep class com.example.iposapk.PatenNative { *; }
-keepclasseswithmembernames class * {
    native <methods>;
}
