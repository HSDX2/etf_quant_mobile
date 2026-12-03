# Flutter 官方 R8 规则（保持 Flutter Engine 与插件不被混淆）
-keep class io.flutter.** { *; }
-keep class com.etf.quant.** { *; }
-dontwarn io.flutter.**
-keep class com.google.gson.** { *; }

# sqflite
-keep class com.tekartik.sqflite.** { *; }
-dontwarn com.tekartik.sqflite.**

# path_provider / shared_preferences
-keep class io.flutter.plugins.** { *; }

# google_mlkit_text_recognition：禁止混淆 ML Kit 及 gms 内部类
# （zz* 自动生成类靠反射注入组件，被混淆后运行时 getClass() NPE）
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text.** { *; }
# 只内置中文模型，其他语言模型未打包，忽略 R8 缺失类警告
-dontwarn com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions$Builder
-dontwarn com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
-dontwarn com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions$Builder
