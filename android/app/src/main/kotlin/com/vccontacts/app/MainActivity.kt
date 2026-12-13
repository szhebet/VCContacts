package com.vccontacts.app

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Нативный мост для голосовых заметок.
 *
 * Запись: AudioRecord (PCM 16 кГц, моно) сразу в WAV — этот формат читает
 * whisper.cpp. Воспроизведение: MediaPlayer. Файлы лежат в приватном
 * каталоге приложения, путь создаёт Dart-сторона.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "vccontacts/voice_notes"
    private val sharedVCardChannelName = "vccontacts/shared_vcard"

    private val vcardMimeTypes = setOf(
        "text/x-vcard",
        "text/vcard",
        "text/directory",
        "application/x-vcard",
        "application/vcard",
    )

    private var sharedVCardChannel: MethodChannel? = null
    private var sharedVCardHandlerReady = false
    private var initialSharedIntentConsumed = false
    private val pendingSharedPaths = mutableListOf<String>()
    private val sharedVCardExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var player: MediaPlayer? = null
    private var playResult: MethodChannel.Result? = null

    private var audioRecord: AudioRecord? = null
    private var recordThread: Thread? = null
    private var recordFile: RandomAccessFile? = null
    private var recordPath: String? = null

    @Volatile
    private var recording = false
    private var recordSamples = 0L

    private val sampleRate = 16000

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        return FlutterEngineCache.getInstance().get(VcApplication.ENGINE_ID)
            ?: super.provideFlutterEngine(context)!!
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "path is empty", null)
                        } else {
                            startRecording(path, result)
                        }
                    }
                    "stopRecording" -> stopRecording(result)
                    "play" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "path is empty", null)
                        } else {
                            play(path, result)
                        }
                    }
                    "stopPlayback" -> {
                        stopPlayback()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        installSharedVCardChannel(flutterEngine)
    }

    private fun installSharedVCardChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            sharedVCardChannelName,
        )
        sharedVCardChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    sharedVCardHandlerReady = true
                    val paths = mutableListOf<String>()
                    paths.addAll(pendingSharedPaths)
                    pendingSharedPaths.clear()

                    val source = if (initialSharedIntentConsumed) null else intent
                    initialSharedIntentConsumed = true

                    if (source != null && isVCardIntent(source)) {
                        // Intent очищаем только после копирования: вместе с
                        // ним действует и разрешение на чтение content:// URI.
                        copySharedIntent(source) { copied ->
                            setIntent(Intent())
                            paths.addAll(copied)
                            result.success(paths)
                        }
                    } else {
                        setIntent(Intent())
                        result.success(paths)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (!isVCardIntent(intent)) return
        // Не заменяем activity.intent до копирования, иначе система может
        // отозвать выданное этому Intent разрешение на content:// URI.
        // getIntent() намеренно не обновляем: повторный takeInitial не нужен.
        copySharedIntent(intent) { paths ->
            if (paths.isEmpty()) return@copySharedIntent
            if (sharedVCardHandlerReady) {
                sharedVCardChannel?.invokeMethod("onSharedVcards", paths)
            } else {
                pendingSharedPaths.addAll(paths)
            }
        }
    }

    private fun isVCardIntent(source: Intent): Boolean {
        val action = source.action
        if (action != Intent.ACTION_SEND &&
            action != Intent.ACTION_SEND_MULTIPLE &&
            action != Intent.ACTION_VIEW
        ) {
            return false
        }

        val mime = source.type?.lowercase(Locale.ROOT)
        if (mime != null && vcardMimeTypes.contains(mime)) return true

        val uri = source.data ?: sharedUris(source).firstOrNull()
        val name = uri?.lastPathSegment?.lowercase(Locale.ROOT) ?: ""
        if (name.endsWith(".vcf") || name.endsWith(".vcard")) return true

        val text = source.getStringExtra(Intent.EXTRA_TEXT)
        return text?.contains("BEGIN:VCARD", ignoreCase = true) == true
    }

    private fun sharedUris(source: Intent): List<Uri> {
        val result = mutableListOf<Uri>()
        when (source.action) {
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let {
                    result.add(it)
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                @Suppress("DEPRECATION")
                source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                    ?.let { result.addAll(it) }
            }
            Intent.ACTION_VIEW -> source.data?.let { result.add(it) }
        }
        source.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { result.add(it) }
            }
        }
        return result.distinct()
    }

    private fun copySharedIntent(
        source: Intent,
        onDone: (List<String>) -> Unit,
    ) {
        val uris = sharedUris(source)
        val text = source.getStringExtra(Intent.EXTRA_TEXT)
        sharedVCardExecutor.execute {
            val paths = mutableListOf<String>()
            val dir = File(cacheDir, "shared_vcards")
            dir.mkdirs()
            val stamp = System.nanoTime()

            uris.forEachIndexed { index, uri ->
                val target = File(dir, "shared_${stamp}_$index.vcf")
                try {
                    // file:// из файлового менеджера читаем напрямую:
                    // ContentResolver не всегда умеет открывать такие URI.
                    val input = if (uri.scheme == "file") {
                        uri.path?.let { File(it).inputStream() }
                    } else {
                        contentResolver.openInputStream(uri)
                    }
                    input?.use { stream ->
                        target.outputStream().use { output ->
                            stream.copyTo(output)
                        }
                    }
                    if (target.length() > 0L) {
                        paths.add(target.absolutePath)
                    } else {
                        target.delete()
                    }
                } catch (_: Exception) {
                    target.delete()
                }
            }

            if (paths.isEmpty() &&
                text != null &&
                text.contains("BEGIN:VCARD", ignoreCase = true)
            ) {
                val target = File(dir, "shared_${stamp}.vcf")
                try {
                    target.writeText(text, Charsets.UTF_8)
                    paths.add(target.absolutePath)
                } catch (_: Exception) {
                    target.delete()
                }
            }

            mainHandler.post { onDone(paths) }
        }
    }

    @SuppressLint("MissingPermission")
    private fun startRecording(path: String, result: MethodChannel.Result) {
        releaseRecorder()
        var record: AudioRecord? = null
        var raf: RandomAccessFile? = null
        try {
            val minBuffer = AudioRecord.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBuffer <= 0) {
                result.error("record_buffer", "invalid audio buffer size", null)
                return
            }
            val bufferSize = maxOf(minBuffer * 2, 4096)
            record = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferSize,
            )
            if (record.state != AudioRecord.STATE_INITIALIZED) {
                record.release()
                result.error("record_init", "AudioRecord is not initialized", null)
                return
            }

            File(path).parentFile?.mkdirs()
            raf = RandomAccessFile(File(path), "rw")
            raf.setLength(0)
            writeWavHeader(raf, 0)

            record.startRecording()
            audioRecord = record
            recordFile = raf
            recordPath = path
            recordSamples = 0
            recording = true

            val localRecord = record
            val localRaf = raf
            recordThread = Thread {
                val samples = ShortArray(bufferSize / 2)
                val bytes = ByteArray(samples.size * 2)
                try {
                    while (recording) {
                        val n = localRecord.read(samples, 0, samples.size)
                        if (n > 0) {
                            var j = 0
                            for (i in 0 until n) {
                                val s = samples[i].toInt()
                                bytes[j++] = (s and 0xFF).toByte()
                                bytes[j++] = ((s shr 8) and 0xFF).toByte()
                            }
                            localRaf.write(bytes, 0, n * 2)
                            recordSamples += n
                        } else if (n < 0) {
                            break
                        }
                    }
                } catch (_: Exception) {
                    // Остановка/освобождение могут прервать чтение.
                }
            }.also { it.start() }
            result.success(null)
        } catch (e: Exception) {
            recording = false
            try {
                record?.stop()
            } catch (_: Exception) {
            }
            try {
                record?.release()
            } catch (_: Exception) {
            }
            try {
                raf?.close()
            } catch (_: Exception) {
            }
            audioRecord = null
            recordFile = null
            recordPath = null
            File(path).delete()
            result.error("record_start", e.message ?: "cannot start recording", null)
        }
    }

    private fun stopRecording(result: MethodChannel.Result) {
        val record = audioRecord
        val raf = recordFile
        val path = recordPath
        if (record == null || raf == null || path == null) {
            result.success(null)
            return
        }

        recording = false
        try {
            record.stop()
        } catch (_: Exception) {
        }
        try {
            recordThread?.join(1500)
        } catch (_: Exception) {
        }
        recordThread = null
        try {
            record.release()
        } catch (_: Exception) {
        }
        audioRecord = null
        recordFile = null
        recordPath = null

        val dataSize = recordSamples * 2
        try {
            writeWavHeader(raf, dataSize)
        } catch (_: Exception) {
        }
        try {
            raf.close()
        } catch (_: Exception) {
        }

        val durationMs = recordSamples * 1000 / sampleRate
        result.success(mapOf("path" to path, "durationMs" to durationMs))
    }

    private fun writeWavHeader(raf: RandomAccessFile, dataSize: Long) {
        val byteRate = sampleRate * 2 // mono, 16 bit
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray(Charsets.US_ASCII))
        header.putInt((36 + dataSize).toInt())
        header.put("WAVE".toByteArray(Charsets.US_ASCII))
        header.put("fmt ".toByteArray(Charsets.US_ASCII))
        header.putInt(16) // fmt chunk size
        header.putShort(1) // PCM
        header.putShort(1) // mono
        header.putInt(sampleRate)
        header.putInt(byteRate)
        header.putShort(2) // block align
        header.putShort(16) // bits per sample
        header.put("data".toByteArray(Charsets.US_ASCII))
        header.putInt(dataSize.toInt())
        raf.seek(0)
        raf.write(header.array())
    }

    private fun play(path: String, result: MethodChannel.Result) {
        stopPlayback()
        if (!File(path).exists()) {
            result.error("play_missing", "file not found", null)
            return
        }
        try {
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .build(),
            )
            mp.setDataSource(path)
            mp.setOnCompletionListener { finishPlay(null) }
            mp.setOnErrorListener { _, what, extra ->
                finishPlay("playback error $what/$extra")
                true
            }
            mp.prepare()
            player = mp
            playResult = result
            mp.start()
        } catch (e: Exception) {
            releasePlayer()
            playResult = null
            result.error("play_start", e.message ?: "cannot play", null)
        }
    }

    private fun stopPlayback() {
        val pending = playResult
        playResult = null
        releasePlayer()
        pending?.success(null)
    }

    private fun finishPlay(error: String?) {
        val pending = playResult
        playResult = null
        releasePlayer()
        if (pending != null) {
            if (error == null) {
                pending.success(null)
            } else {
                pending.error("playback", error, null)
            }
        }
    }

    private fun releasePlayer() {
        val mp = player
        player = null
        if (mp != null) {
            try {
                mp.setOnCompletionListener(null)
            } catch (_: Exception) {
            }
            try {
                mp.setOnErrorListener(null)
            } catch (_: Exception) {
            }
            try {
                mp.stop()
            } catch (_: Exception) {
            }
            try {
                mp.reset()
            } catch (_: Exception) {
            }
            try {
                mp.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun releaseRecorder() {
        val record = audioRecord
        recording = false
        try {
            record?.stop()
        } catch (_: Exception) {
        }
        try {
            recordThread?.join(1500)
        } catch (_: Exception) {
        }
        recordThread = null
        try {
            record?.release()
        } catch (_: Exception) {
        }
        try {
            recordFile?.close()
        } catch (_: Exception) {
        }
        audioRecord = null
        recordFile = null
        recordPath = null
    }

    override fun onDestroy() {
        stopPlayback()
        releaseRecorder()
        super.onDestroy()
    }
}
