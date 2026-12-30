# flutter_local_notifications uses Gson TypeToken reflection.
# Without generic signatures / kept classes R8 causes:
# java.lang.RuntimeException: Missing type parameter
# in FlutterLocalNotificationsPlugin and ScheduledNotificationReceiver.
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.reflect.TypeToken { *; }
-keepclassmembers class * extends com.google.gson.reflect.TypeToken { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keepclassmembers class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.google.gson.**
