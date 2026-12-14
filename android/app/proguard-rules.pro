# WireGuard tunnel library talks to its native layer over JNI.
-keep class com.wireguard.** { *; }
-keepclassmembers class com.wireguard.** { *; }

# Keep the VpnService entry point referenced from the manifest.
-keep class com.wireguard.android.backend.GoBackend$VpnService { *; }
