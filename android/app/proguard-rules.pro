# MediaPipe reaches its own classes, the logger and protobuf fields from native
# code or by reflection. Without these every cutout fails in a release build.
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite { <fields>; }
-keep class com.google.mediapipe.** { *; }
-keep class com.google.common.flogger.** { *; }

# Left out in build.gradle.kts. Only RemoteLoggingClient names them, and the
# interactive segmenter does not use it. Listed one by one, so that a new
# version needing more of them fails the build.
-dontwarn com.google.android.datatransport.Encoding
-dontwarn com.google.android.datatransport.Event
-dontwarn com.google.android.datatransport.Transformer
-dontwarn com.google.android.datatransport.Transport
-dontwarn com.google.android.datatransport.TransportFactory
-dontwarn com.google.android.datatransport.cct.CCTDestination
-dontwarn com.google.android.datatransport.runtime.Destination
-dontwarn com.google.android.datatransport.runtime.TransportRuntime

# Annotations and features of MediaPipe that the cutout does not use.
-dontwarn com.google.ai.edge.litertlm.Backend
-dontwarn com.google.ai.edge.litertlm.Backend$CPU
-dontwarn com.google.ai.edge.litertlm.Backend$GPU
-dontwarn com.google.ai.edge.litertlm.Backend$NPU
-dontwarn com.google.ai.edge.litertlm.EmbeddingEngine
-dontwarn com.google.ai.edge.litertlm.EmbeddingEngineConfig
-dontwarn com.google.ai.edge.litertlm.EmbeddingOptions
-dontwarn com.google.ai.edge.litertlm.EmbeddingResponse
-dontwarn com.google.ai.edge.litertlm.InputData$Image
-dontwarn com.google.auto.value.AutoValue
-dontwarn com.google.auto.value.AutoValue$Builder
-dontwarn com.google.auto.value.extension.memoized.Memoized
-dontwarn com.google.mediapipe.proto.CalculatorProfileProto$CalculatorProfile
-dontwarn com.google.mediapipe.proto.GraphTemplateProto$CalculatorGraphTemplate
-dontwarn javax.annotation.Nullable
