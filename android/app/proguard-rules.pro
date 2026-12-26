# Keep Flutter engine and plugin entry points intact while R8 shrinks and
# obfuscates Android bytecode in release builds.

-keep class ir.dastresa.dastresa_mobile.** { *; }
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }

# Keep JNI bridges and native method signatures (pdfrx/pdfium, tesseract_ocr).
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class com.github.dart_lang.jni.** { *; }
-keep class io.paratoner.tesseract_ocr.** { *; }
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }

# Keep AndroidManifest-declared services, receivers, and secure storage classes.
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.just_audio.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# Preserve attributes needed for generic signatures and retracing while hiding
# original source file names from runtime stack traces.
-keepattributes LineNumberTable,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations
-renamesourcefileattribute SourceFile
