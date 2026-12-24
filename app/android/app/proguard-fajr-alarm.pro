# Fajr alarm: TensorFlow Lite runs through dart:ffi, without the GPU
# delegate (left out in build.gradle.kts). Its Java API still names the GPU
# classes, so R8 must not stop on them, and must keep the classes the
# native library looks up.
-dontwarn org.tensorflow.lite.gpu.**
-keep class org.tensorflow.lite.** { *; }
