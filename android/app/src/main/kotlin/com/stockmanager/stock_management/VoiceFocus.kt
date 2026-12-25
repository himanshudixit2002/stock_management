package com.stockmanager.stock_management

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Nova and the other sounds of the phone.
 *
 * While she speaks, music goes down instead of stopping. When a call comes in,
 * or the headphones are pulled out, the app is told to be quiet. The other half
 * is lib/services/voice/voice_focus.dart.
 */
class VoiceFocus(messenger: BinaryMessenger, private val context: Context) {
    private val channel = MethodChannel(messenger, "smartshelf/voice_focus")
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var request: AudioFocusRequest? = null
    private var held = false

    private val onFocus = AudioManager.OnAudioFocusChangeListener { change ->
        // A short beep of another app only asks her to be softer, and she goes on.
        if (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) lost()
    }

    private val onHeadphones = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = lost()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hold" -> result.success(hold())
                "letGo" -> { letGo(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    /** False during a call, and while the phone rings: whoever is on it hears the shop's sums otherwise. */
    private fun hold(): Boolean {
        if (audio.mode == AudioManager.MODE_IN_CALL || audio.mode == AudioManager.MODE_IN_COMMUNICATION) return false
        if (held) return true
        val how = AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
        val answer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val speech = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            val asked = AudioFocusRequest.Builder(how)
                .setAudioAttributes(speech)
                .setOnAudioFocusChangeListener(onFocus)
                .build()
            request = asked
            audio.requestAudioFocus(asked)
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(onFocus, AudioManager.STREAM_MUSIC, how)
        }
        // Android says no only to an app that has to be quiet now: a call is coming in.
        if (answer == AudioManager.AUDIOFOCUS_REQUEST_FAILED) {
            request = null
            return false
        }
        held = true
        ContextCompat.registerReceiver(
            context,
            onHeadphones,
            IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        return true
    }

    /** Also called when the app closes: the shop's music would stay low. */
    fun letGo() {
        if (!held) return
        held = false
        context.unregisterReceiver(onHeadphones)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            request?.let { audio.abandonAudioFocusRequest(it) }
            request = null
        } else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(onFocus)
        }
    }

    private fun lost() {
        letGo()
        channel.invokeMethod("lost", null)
    }
}
