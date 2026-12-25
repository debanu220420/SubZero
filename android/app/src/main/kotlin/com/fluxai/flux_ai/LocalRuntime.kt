package com.fluxai.flux_ai

import android.content.Context
import android.os.Build
import android.os.PowerManager
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class LocalRuntime(private val context:Context,private val send:(Map<String,Any>)->Unit) {
    private val loaded=try{System.loadLibrary("flux_local");true}catch(error: LinkageError){android.util.Log.w("FluxLocal", "Native inference library unavailable", error);false}
    private val busy=AtomicBoolean(false)
    private val stopped=AtomicBoolean(false)
    private val worker=Executors.newSingleThreadExecutor()
    private val asset="models/qwen2.5-0.5b-instruct-q4_k_m.gguf"
    private val expected="74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db"
    private val size=491400032L
    private val model get()=File(context.noBackupFilesDir,"qwen2.5-0.5b-instruct-q4_k_m.gguf")
    private val pm=context.getSystemService(PowerManager::class.java)
    // Readability is checked here. Exact length and SHA-256 are checked on extraction.
    private fun bundled() = try {
        context.assets.open(asset, android.content.res.AssetManager.ACCESS_STREAMING).use { true }
    } catch (_: java.io.IOException) { false }

    private fun blocked(): String? = when {
        !loaded -> "The Android native inference library failed to load (${Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown ABI"})."
        model.length() != size && !bundled() -> "The Qwen model asset is missing. Install the full ARM64 Subzero APK."
        hot() -> "The phone is too hot for local generation. Let it cool and retry."
        else -> null
    }

    private fun hot() = Build.VERSION.SDK_INT >= 29 &&
        pm.currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE

    fun status(): Map<String, Any> {
        val blocker = blocked()
        return mapOf("runtime" to loaded, "bundled" to bundled(), "ready" to (blocker == null),
            "blocker" to (blocker ?: ""), "extracted" to (model.length() == size),
            "busy" to busy.get(), "thermal" to if (Build.VERSION.SDK_INT >= 29) pm.currentThermalStatus else -1)
    }

    fun start(prompt: String, maxTokens: Int, temperature: Float): String? {
        blocked()?.let { return it }
        if (!busy.compareAndSet(false, true)) return "Local generation is already active."
        stopped.set(false)
        try {
            nativeReset()
        } catch (error: LinkageError) {
            busy.set(false)
            android.util.Log.w("FluxLocal", "Local JNI entry point unavailable", error)
            return "The local inference library is incompatible with this Android build."
        }
        worker.submit{
            try {
                send(mapOf("type" to "status","text" to "Loading local model"))
                if(model.length()!=size){
                    val partial=File(context.noBackupFilesDir,"qwen.gguf.part")
                    try{
                        val digest=MessageDigest.getInstance("SHA-256")
                        context.assets.open(asset).use{input->FileOutputStream(partial).use{out->
                            val buffer=ByteArray(1024*1024)
                            while(true){
                                if(stopped.get())throw InterruptedException()
                                val n=input.read(buffer);if(n<0)break
                                digest.update(buffer,0,n);out.write(buffer,0,n)
                            };out.fd.sync()
                        }}
                        val hash=digest.digest().joinToString(""){"%02x".format(it)}
                        check(partial.length()==size&&hash==expected);check(partial.renameTo(model))
                    }finally{if(partial.exists())partial.delete()}
                }
                if(stopped.get()||hot())throw InterruptedException()
                val threads=if(pm.isPowerSaveMode||(Build.VERSION.SDK_INT>=29&&pm.currentThermalStatus>=PowerManager.THERMAL_STATUS_MODERATE))2 else minOf(4,Runtime.getRuntime().availableProcessors())
                val code=nativeGenerate(model.absolutePath.toByteArray(),prompt.toByteArray(),maxTokens.coerceIn(1,512),temperature,threads)
                when(code){0->send(mapOf("type" to "done"));1->send(mapOf("type" to "cancelled"));-3->send(mapOf("type" to "error","text" to "Local context is full. Start a shorter chat."));else->send(mapOf("type" to "error","text" to "Local inference failed ($code)."))}
            }catch(_:InterruptedException){send(mapOf("type" to "cancelled"))}
            catch(_:Exception){send(mapOf("type" to "error","text" to "Unable to prepare the verified model. Check available storage."))}
            catch(error: LinkageError){android.util.Log.w("FluxLocal", "Local generation JNI failed", error);send(mapOf("type" to "error","text" to "The local inference library is incompatible with this Android build."))}
            finally{busy.set(false)}
        }
        return null
    }
    @Suppress("unused")
    fun onNativeChunk(bytes:ByteArray){if(!stopped.get())send(mapOf("type" to "delta","text" to String(bytes,Charsets.UTF_8)))}
    fun cancel(){stopped.set(true);if(loaded)try { nativeCancel() } catch (_: LinkageError) {}}
    fun close(){cancel();worker.shutdown()}
    private external fun nativeReset()
    private external fun nativeCancel()
    private external fun nativeGenerate(model:ByteArray,prompt:ByteArray,maxTokens:Int,temperature:Float,threads:Int):Int
}

