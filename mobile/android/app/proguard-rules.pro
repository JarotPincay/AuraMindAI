-keep class org.vosk.** { *; }
-keep class com.sun.jna.** { *; }
# JNA references desktop AWT types that Android does not provide.
-dontwarn java.awt.Component
-dontwarn java.awt.GraphicsEnvironment
-dontwarn java.awt.HeadlessException
-dontwarn java.awt.Window
