# OmniReader Android R8 / ProGuard Rules

# 1. kotlinx.serialization (models, Companion, $$serializer)
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.omnireader.**$$serializer { *; }
-keepclassmembers class com.omnireader.** {
    *** Companion;
}
-keepclasseswithmembers class com.omnireader.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep @kotlinx.serialization.Serializable class com.omnireader.** { *; }

# 2. WebView @JavascriptInterface bridge (foliate-js EPUB host & runtime)
-keepattributes JavascriptInterface
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepclassmembers class com.omnireader.feature.ui.reader.** {
    public void onHostReady(...);
    public void onReady(...);
    public void onTocLoaded(...);
    public void onRelocate(...);
    public void onLocationChanged(...);
    public void onTapZone(...);
    public void onBoundaryReached(...);
    public void onHighlightCreated(...);
    public void onError(...);
}

# 3. androidx.pdf (PdfViewerFragment & Document Service)
-keep class androidx.pdf.** { *; }
-dontwarn androidx.pdf.**


# 5. Kotlin Coroutines & Java 8+ stdlib safety
-dontwarn kotlinx.coroutines.**
-dontwarn java.lang.invoke.StringConcatFactory

# 6. Android TextToSpeech callbacks & OmniReader TTS driver
-keepclassmembers class * implements android.speech.tts.TextToSpeech$OnInitListener {
    public void onInit(int);
}
-keep class * extends android.speech.tts.UtteranceProgressListener {
    public void onStart(...);
    public void onDone(...);
    public void onError(...);
}
-keep class com.omnireader.feature.ui.tts.** { *; }
