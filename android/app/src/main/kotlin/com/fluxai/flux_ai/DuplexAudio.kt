package com.fluxai.flux_ai

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.*
import android.media.audiofx.AcousticEchoCanceler
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// The Dart session pulls one 40 ms PCM frame at a time. No disk or background service.
class DuplexAudio(private val activity: Activity, private val channel: MethodChannel) {
    private val manager = activity.getSystemService(AudioManager::class.java)
    private val capture = Executors.newSingleThreadExecutor()
    private val playback = Executors.newSingleThreadExecutor()
    private var input: AudioRecord? = null
    private var output: AudioTrack? = null
    private val playbackLock = Any()
    private var playbackEpoch = 0
    private var echo: AcousticEchoCanceler? = null
    private var permission: MethodChannel.Result? = null
    private var foreground = false
    private var focused = false
    private val focus = AudioManager.OnAudioFocusChangeListener { change ->
        if (change < 0) activity.runOnUiThread { interrupt() }
    }
    private val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val request = if (Build.VERSION.SDK_INT >= 26)
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(attrs).setOnAudioFocusChangeListener(focus).build() else null

    fun resume() { foreground = true }
    fun pause() { foreground = false; if (input != null) interrupt() }
    fun destroy() { pause(); capture.shutdownNow(); playback.shutdownNow() }
    private fun interrupt() {
        val active = input != null || permission != null
        stop()
        if (active) channel.invokeMethod("interrupted", null)
    }
    fun granted(ok: Boolean) {
        val pending = permission
        permission = null
        pending?.success(ok)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            try { handle(call, result) } catch (_: Exception) {
                stop()
                result.error("AUDIO", "Audio unavailable", null)
            }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permission" -> {
                check(foreground && permission == null)
                if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                    result.success(true)
                else {
                    permission = result
                    activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 43)
                }
            }
            "start" -> {
                check(foreground && input == null && activity.hasWindowFocus())
                check(activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                val state = if (Build.VERSION.SDK_INT >= 26) manager.requestAudioFocus(request!!)
                    else manager.requestAudioFocus(focus, AudioManager.STREAM_VOICE_CALL, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                check(state == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
                focused = true
                val mono = AudioFormat.CHANNEL_IN_MONO
                val pcm = AudioFormat.ENCODING_PCM_16BIT
                val size = AudioRecord.getMinBufferSize(24000, mono, pcm)
                check(size > 0)
                input = AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 24000, mono, pcm, maxOf(7680, size))
                if (AcousticEchoCanceler.isAvailable()) {
                    echo = AcousticEchoCanceler.create(input!!.audioSessionId)
                    echo?.enabled = true
                }
                output = AudioTrack.Builder().setAudioAttributes(attrs)
                    .setAudioFormat(AudioFormat.Builder().setEncoding(pcm).setSampleRate(24000)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build()).build()
                output!!.play()
                input!!.startRecording()
                check(input!!.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                result.success(null)
            }
            "read" -> {
                val mic = checkNotNull(input)
                capture.execute {
                    val frame = ByteArray(1920)
                    val count = runCatching { mic.read(frame, 0, frame.size) }.getOrDefault(-1)
                    activity.runOnUiThread {
                        if (mic === input && count > 0) result.success(if (count == frame.size) frame else frame.copyOf(count))
                        else result.error("MIC", "Capture stopped", null)
                    }
                }
            }
            "write" -> {
                val speaker = checkNotNull(output)
                val data = call.arguments as ByteArray
                val epoch = playbackEpoch
                playback.execute {
                    val success = runCatching {
                        var offset = 0
                        while (offset < data.size) {
                            val written = synchronized(playbackLock) {
                                if (epoch != playbackEpoch) -1 else
                                    speaker.write(data, offset, data.size - offset, AudioTrack.WRITE_NON_BLOCKING)
                            }
                            if (written < 0) break
                            if (written == 0) Thread.sleep(10)
                            offset += written
                        }
                        offset == data.size
                    }.getOrDefault(false)
                    activity.runOnUiThread { result.success(success) }
                }
            }
            "flush" -> {
                val track = checkNotNull(output)
                val ms = synchronized(playbackLock) {
                    playbackEpoch++
                    track.pause()
                    val played = track.playbackHeadPosition / 24
                    track.flush()
                    track.play()
                    played
                }
                result.success(ms)
            }
            "stop" -> { stop(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun stop() {
        granted(false)
        echo?.release()
        echo = null
        input?.let { runCatching { it.stop() }; it.release() }
        input = null
        synchronized(playbackLock) {
            playbackEpoch++
            output?.let { runCatching { it.pause(); it.flush() }; it.release() }
            output = null
        }
        if (focused) {
            focused = false
            if (Build.VERSION.SDK_INT >= 26) manager.abandonAudioFocusRequest(request!!)
            else manager.abandonAudioFocus(focus)
        }
    }
}
