# AirShip Android R8 / ProGuard Rules

# Preserve JNA native bridge classes and callbacks required by UniFFI
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.Library { *; }
-keep class * implements com.sun.jna.Callback { *; }
-keep class * extends com.sun.jna.Structure { *; }
-keep class * implements com.sun.jna.Structure$ByValue { *; }
-keep class * implements com.sun.jna.Structure$ByReference { *; }
-dontwarn com.sun.jna.**

# Preserve generated UniFFI Kotlin bindings for airship-ffi
-keep class uniffi.** { *; }
-dontwarn uniffi.**

