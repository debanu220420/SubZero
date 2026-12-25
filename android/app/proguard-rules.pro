# This class is also called by JNI using its binary name and callback.
-keep class com.fluxai.flux_ai.LocalRuntime {
    native <methods>;
    public void onNativeChunk(byte[]);
}
