package id.sch.portalsiswa.portal_siswa

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "portal_siswa/device_features"
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeech: Pair<String, Double>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Nonaktifkan sementara FLAG_SECURE agar layar & QR bisa direkam/screenshot
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this, this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureScreen" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(true)
                    }

                    "speakAttendance" -> {
                        val text = call.argument<String>("text") ?: ""
                        val minVolume = call.argument<Double>("minVolumeFraction") ?: 0.5
                        if (text.isNotBlank()) {
                            speakWithMinimumVolume(text, minVolume)
                        }
                        result.success(true)
                    }

                    "setMaxBrightness" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            val lp = window.attributes
                            lp.screenBrightness = if (enabled) {
                                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_FULL
                            } else {
                                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            }
                            window.attributes = lp
                        }
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            val engine = tts ?: return
            val idLocale = Locale.forLanguageTag("id-ID")
            val res = engine.setLanguage(idLocale)
            if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
                engine.setLanguage(Locale.getDefault())
            }
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            ttsReady = true
            val queued = pendingSpeech
            if (queued != null) {
                pendingSpeech = null
                speakWithMinimumVolume(queued.first, queued.second)
            }
        }
    }

    private fun speakWithMinimumVolume(text: String, minVolumeFraction: Double) {
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager != null) {
                val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                if (maxVol > 0) {
                    val clampedFraction = minVolumeFraction.coerceIn(0.1, 1.0)
                    val targetVol = max(1, (maxVol * clampedFraction).roundToInt())
                    val currentVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                    if (currentVol < targetVol) {
                        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, targetVol, 0)
                    }
                }
            }
        } catch (_: SecurityException) {
            // Sebagian perangkat dengan mode DND ketat membatasi setStreamVolume
        } catch (_: Exception) {
        }

        val engine = tts
        if (engine == null || !ttsReady) {
            pendingSpeech = Pair(text, minVolumeFraction)
            return
        }

        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_MUSIC)
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, "att_${System.currentTimeMillis()}")
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
