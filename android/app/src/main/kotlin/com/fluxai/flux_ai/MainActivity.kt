package com.fluxai.flux_ai

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.Locale
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private lateinit var duplex: DuplexAudio
    private val io = Executors.newSingleThreadExecutor()
    private lateinit var db: ChatDatabase
    private lateinit var runtime: LocalRuntime
    private val vault by lazy { getSharedPreferences("vault", MODE_PRIVATE) }
    private val prefs by lazy { getSharedPreferences("configuration", MODE_PRIVATE) }
    private var attachmentResult: MethodChannel.Result? = null
    private var voiceResult: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private var pendingOffline = true
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var speechEpoch = 0
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? = null
    private var localSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        duplex = DuplexAudio(this, MethodChannel(engine.dartExecutor.binaryMessenger,"flux_ai/duplex"))
        db = ChatDatabase()
        runtime = LocalRuntime(this) { event -> runOnUiThread { localSink?.success(event) } }
        if (Build.VERSION.SDK_INT >= 29) {
            val pm = getSystemService(PowerManager::class.java)
            thermalListener = PowerManager.OnThermalStatusChangedListener { if(it >= PowerManager.THERMAL_STATUS_SEVERE) runtime.cancel() }
            pm.addThermalStatusListener(mainExecutor, thermalListener!!)
        }
        EventChannel(engine.dartExecutor.binaryMessenger,"flux_ai/local").setStreamHandler(object: EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) { localSink = events; events.success(mapOf("type" to "ready")) }
            override fun onCancel(arguments: Any?) { localSink = null; runtime.cancel() }
        })
        MethodChannel(engine.dartExecutor.binaryMessenger,"flux_ai/native").setMethodCallHandler { call, result ->
            when(call.method) {
                "readProviders" -> disk(result) { prefs.getString("providers","[]") }
                "writeProviders" -> disk(result) { check(prefs.edit().putString("providers",call.arguments as String).commit()); null }
                "saveKey" -> disk(result) { saveKey(call.argument<String>("id")!!,call.argument<String>("value")!!); null }
                "readKey" -> disk(result) { readKey(call.arguments as String) }
                "deleteKey" -> disk(result) { check(vault.edit().remove(call.arguments as String).commit()); null }
                "history" -> disk(result) {
                    val list = ArrayList<String>()
                    db.readableDatabase.rawQuery("SELECT payload FROM chats ORDER BY updated DESC LIMIT 200",null).use {
                        while(it.moveToNext()) list.add(it.getString(0))
                    };list
                }
                "saveChat" -> disk(result) {
                    val values=ContentValues().apply {
                        put("id",call.argument<String>("id"));put("updated",(call.argument<Number>("updated")!!).toLong());put("payload",call.argument<String>("json"))
                    }
                    check(db.writableDatabase.insertWithOnConflict("chats", null, values, SQLiteDatabase.CONFLICT_REPLACE) != -1L)
                    null
                }
                "deleteChat" -> disk(result) { db.writableDatabase.delete("chats","id=?", arrayOf(call.arguments as String));null }
                "clearHistory" -> disk(result) { db.writableDatabase.delete("chats",null,null);null }
                "pickAttachment" -> pickAttachment(result)
                "voiceStatus" -> result.success(mapOf("offline" to speechAvailable(true), "system" to speechAvailable(false)))
                "finishVoice" -> {
                    try { recognizer?.stopListening(); result.success(null) }
                    catch (_: Exception) { result.error("VOICE", "Could not finish Android speech recognition.", null) }
                }
                "listen" -> listen(call.argument<Boolean>("offline") ?: true,result)
                "stopVoice" -> { stopRecognition(null);stopPlayback();result.success(null) }
                "speak" -> speak(call.argument<String>("text") ?: "",call.argument<Boolean>("offline") ?: true,result)
                "localStatus" -> disk(result) { runtime.status() }
                "startLocal" -> {
                    if(localSink==null) result.error("LOCAL","Local event stream is not open.",null)
                    else {
                        val failure = runtime.start(call.argument<String>("prompt")!!,
                            call.argument<Int>("maxTokens")!!,call.argument<Double>("temperature")!!.toFloat())
                        if (failure == null) result.success(null)
                        else result.error("LOCAL", failure, null)
                    }
                }
                "stopLocal" -> { runtime.cancel();result.success(null) }
                else -> result.notImplemented()
            }
        }
    }
    private fun disk(
        result: MethodChannel.Result,
        failure: (Exception) -> Pair<String, String> = { "STORAGE" to "Local storage operation failed." },
        block: () -> Any?
    ) {
        io.submit {
            try { val value = block(); runOnUiThread { result.success(value) } }
            catch (error: Exception) {
                val (code, message) = failure(error)
                runOnUiThread { result.error(code, message, null) }
            }
        }
    }
    private fun secretKey(): SecretKey {
        val ks=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing=ks.getKey("flux_credentials_v1",null)
        if(existing is SecretKey)return existing
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder("flux_credentials_v1",KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).setRandomizedEncryptionRequired(true).build())
        }.generateKey()
    }
    private fun saveKey(id:String,value:String) {
        require(id.length in 1..120 && value.length in 1..16384)
        val cipher=Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE,secretKey());updateAAD(id.toByteArray()) }
        val ciphertext=cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        val packed=Base64.encodeToString(cipher.iv,Base64.NO_WRAP)+":"+Base64.encodeToString(ciphertext,Base64.NO_WRAP)
        check(vault.edit().putString(id,packed).commit())
    }
    private fun readKey(id:String):String? {
        val raw=vault.getString(id,null) ?:return null
        val parts=raw.split(":")
        val cipher=Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(Cipher.DECRYPT_MODE,secretKey(),GCMParameterSpec(128,Base64.decode(parts[0],Base64.NO_WRAP)));updateAAD(id.toByteArray())
        }
        return String(cipher.doFinal(Base64.decode(parts[1],Base64.NO_WRAP)),StandardCharsets.UTF_8)
    }
    private inner class ChatDatabase : SQLiteOpenHelper(this@MainActivity,"flux_history.db",null,1) {
        override fun onCreate(db:SQLiteDatabase) { db.execSQL("CREATE TABLE chats (id TEXT PRIMARY KEY, updated INTEGER NOT NULL, payload TEXT NOT NULL)");db.execSQL("CREATE INDEX chats_updated ON chats(updated DESC)") }
        override fun onUpgrade(db:SQLiteDatabase,oldVersion:Int,newVersion:Int) {}
        override fun onConfigure(db: SQLiteDatabase) {
            db.rawQuery("PRAGMA secure_delete=ON", null).use { it.moveToFirst() }
        }
    }
    private fun pickAttachment(result:MethodChannel.Result) {
        if(attachmentResult!=null){result.error("BUSY","A picker is already open.",null);return}
        attachmentResult=result
        try { startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE);type="*/*" },41) }
        catch(_:Exception){attachmentResult=null;result.error("PICKER","Document picker unavailable.",null)}
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=41)return
        val result=attachmentResult ?:return;attachmentResult=null
        val uri=data?.data
        if(resultCode!=Activity.RESULT_OK||uri==null){result.success(null);return}
        disk(result, failure = { error ->
            when (error) {
                is AttachmentTooLarge -> "ATTACHMENT_SIZE" to "Files must be 4 MiB or smaller."
                is SecurityException -> "ATTACHMENT_ACCESS" to "This file is no longer accessible. Choose it again from the picker."
                is java.io.FileNotFoundException -> "ATTACHMENT_MISSING" to "Android could not find or open this file. Try a local copy."
                else -> "ATTACHMENT_READ" to "Could not read this file. Try saving a local copy and selecting it again."
            }
        }) {
            val name = runCatching {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                }
            }.getOrNull() ?: "Attachment"
            val mime = runCatching { contentResolver.getType(uri) }.getOrNull() ?: "application/octet-stream"
            val out = ByteArrayOutputStream()
            val input = contentResolver.openInputStream(uri) ?: throw java.io.FileNotFoundException()
            input.use { stream ->
                val bytes = ByteArray(16384)
                while (true) {
                    val n = stream.read(bytes)
                    if (n < 0) break
                    if (out.size() + n > 4 * 1024 * 1024) throw AttachmentTooLarge()
                    out.write(bytes, 0, n)
                }
            }
            mapOf("name" to name, "mime" to mime, "bytes" to out.toByteArray())
        }
    }
    private class AttachmentTooLarge : java.io.IOException()
    private fun speechAvailable(offline: Boolean): Boolean = try {
        if (offline) Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
        else SpeechRecognizer.isRecognitionAvailable(this)
    } catch (_: Exception) { false }

    private fun listen(offline:Boolean,result:MethodChannel.Result) {
        if (!speechAvailable(offline)) {
            result.error("VOICE", if (offline) "On-device recognition is unavailable. Check Android speech settings."
                else "Android has no system speech recognition service.", null)
            return
        }
        if(voiceResult!=null){result.error("BUSY","Voice recognition already active.",null);return}
        voiceResult=result;pendingOffline=offline
        if(checkSelfPermission(Manifest.permission.RECORD_AUDIO)!=PackageManager.PERMISSION_GRANTED){
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO),42);return
        }
        beginRecognition(offline)
    }
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,grants:IntArray) {
        super.onRequestPermissionsResult(code,permissions,grants)
        if(code==43) duplex.granted(grants.firstOrNull()==PackageManager.PERMISSION_GRANTED)
        if(code==42 && voiceResult!=null){if(grants.firstOrNull()==PackageManager.PERMISSION_GRANTED)beginRecognition(pendingOffline)
            else {voiceResult?.error("PERMISSION","Microphone permission is required.",null);voiceResult=null}}
    }
    private fun beginRecognition(offline:Boolean) {
        try {
            stopPlayback()
            recognizer=if(offline){
                if(Build.VERSION.SDK_INT<31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(this))error("Offline recognition unavailable")
                SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            }else{
                check(SpeechRecognizer.isRecognitionAvailable(this));SpeechRecognizer.createSpeechRecognizer(this)
            }
            val session = checkNotNull(recognizer)
            session.setRecognitionListener(object:RecognitionListener {
                override fun onReadyForSpeech(params:Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB:Float) {}
                override fun onBufferReceived(buffer:ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onError(error: Int) {
                    if (recognizer !== session) return
                    val result = voiceResult
                    voiceResult = null
                    recognizer = null
                    session.destroy()
                    val message = when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "No speech was recognized. Try speaking closer to the microphone."
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Allow microphone access in Android settings."
                        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                            "Android speech has no model for this language. Check your speech language downloads."
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "The system speech service reported a network error."
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Android speech is busy. Wait a moment and retry."
                        else -> "Android speech recognition failed (error $error)."
                    }
                    result?.error("VOICE", message, null)
                }
                override fun onResults(results: Bundle?) {
                    if (recognizer === session) stopRecognition(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                }
                override fun onPartialResults(partialResults:Bundle?) {}
                override fun onEvent(eventType:Int,params:Bundle?) {}
            })
            recognizer!!.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,offline)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS,1)
            })
        }catch(_:Exception){recognizer?.destroy();recognizer=null;voiceResult?.error("VOICE","Selected speech recognition mode unavailable.",null);voiceResult=null}
    }
    private fun stopRecognition(text:String?) {
        val session = recognizer
        recognizer = null
        val result = voiceResult
        voiceResult = null
        session?.cancel()
        session?.destroy()
        result?.success(text)
    }
    private fun stopPlayback() {
        speechEpoch++
        tts?.stop()
    }

    private fun speak(text:String,offline:Boolean,result:MethodChannel.Result) {
        val epoch = ++speechEpoch
        fun execute() {
            if (epoch != speechEpoch) { result.success(null); return }
            try{
                val engine=tts ?: error("TTS")
                val voice=engine.voices.filter {
                    (!offline || !it.isNetworkConnectionRequired) &&
                        TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in (it.features ?: emptySet())
                }
                    .sortedBy { if(it.locale.language==Locale.getDefault().language)0 else 1 }.firstOrNull() ?: error("No voice")
                engine.voice=voice
                engine.stop()
                text.chunked(3500).forEachIndexed { i,part -> check(engine.speak(part,if(i==0)TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD,null,"flux-$i")==TextToSpeech.SUCCESS) }
                result.success(null)
            }catch(_:Exception){result.error("VOICE","Selected text-to-speech voice is unavailable.",null)}
        }
        if(ttsReady){execute();return}
        tts?.shutdown()
        tts=TextToSpeech(this){ status -> runOnUiThread {
            if (epoch != speechEpoch) { result.success(null); return@runOnUiThread }
            ttsReady=status==TextToSpeech.SUCCESS
            if(ttsReady)execute() else result.error("VOICE","Text-to-speech initialization failed.",null)
        }}
    }
    override fun onResume() {
        super.onResume()
        if (::duplex.isInitialized) duplex.resume()
    }
    override fun onPause() {
        if (::duplex.isInitialized) duplex.pause()
        super.onPause()
    }
    override fun onStop() {
        super.onStop()
        if(::runtime.isInitialized)runtime.cancel()
        stopRecognition(null);stopPlayback()
    }
    override fun onDestroy() {
        if(Build.VERSION.SDK_INT>=29)thermalListener?.let{getSystemService(PowerManager::class.java).removeThermalStatusListener(it)}
        if(::runtime.isInitialized)runtime.close()
        stopRecognition(null);stopPlayback();tts?.shutdown()
        if (::duplex.isInitialized) duplex.destroy()
        io.shutdown()
        super.onDestroy()
    }
}

