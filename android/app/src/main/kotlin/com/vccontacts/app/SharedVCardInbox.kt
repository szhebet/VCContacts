package com.vccontacts.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Приём vCard из системного «Поделиться» (`ACTION_SEND`,
 * `ACTION_SEND_MULTIPLE`) и «Открыть с помощью» (`ACTION_VIEW`).
 *
 * Состояние живёт на уровне процесса, а не Activity: FlutterEngine создаётся
 * в [VcApplication] и переживает пересоздание Activity. Если хранить
 * «Dart готов» и очередь путей в Activity, то после её пересоздания новый
 * экземпляр не знает, что Dart-обработчик уже зарегистрирован, и импорт
 * молча теряется.
 */
object SharedVCardInbox {
    private const val TAG = "VCContacts"
    private const val channelName = "vccontacts/shared_vcard"
    private const val handledExtra = "com.vccontacts.app.SHARED_VCARD_HANDLED"
    private const val sharedDirName = "shared_vcards"

    private val mimeTypes = setOf(
        "text/x-vcard",
        "text/vcard",
        "text/directory",
        "application/x-vcard",
        "application/vcard",
    )

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private val pendingPaths = mutableListOf<String>()
    private var channel: MethodChannel? = null

    @Volatile
    private var dartReady = false

    /// Регистрирует канал на переданном движке. Вызывается из
    /// `configureFlutterEngine`, в том числе повторно после пересоздания
    /// Activity с тем же движком.
    fun install(flutterEngine: FlutterEngine) {
        val methodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName,
        )
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    dartReady = true
                    val paths = synchronized(pendingPaths) {
                        val copy = pendingPaths.toList()
                        pendingPaths.clear()
                        copy
                    }
                    Log.i(TAG, "shared vCard: Dart ready, pending=${paths.size}")
                    result.success(paths)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Вызывать из `onCreate` и `onNewIntent`.
    ///
    /// Повторная обработка одного и того же Intent отсекается маркером:
    /// Activity может быть пересоздана системой с тем же самым интентом.
    fun handleIntent(context: Context, source: Intent?) {
        if (source == null) return
        if (source.getBooleanExtra(handledExtra, false)) return
        if (!isVCardIntent(source)) return

        source.putExtra(handledExtra, true)
        val action = source.action
        val type = source.type
        val uris = sharedUris(source)
        val text = source.getStringExtra(Intent.EXTRA_TEXT)
        Log.i(
            TAG,
            "shared vCard: action=$action type=$type uris=$uris " +
                "text=${text?.take(40)}",
        )

        val appContext = context.applicationContext
        executor.execute {
            val paths = copyToCache(appContext, uris, text)
            mainHandler.post {
                if (paths.isEmpty()) {
                    Log.w(TAG, "shared vCard: nothing copied")
                    Toast.makeText(
                        appContext,
                        "Не удалось прочитать vCard",
                        Toast.LENGTH_LONG,
                    ).show()
                } else {
                    Log.i(TAG, "shared vCard: copied ${paths.size} file(s)")
                    deliver(paths)
                }
            }
        }
    }

    private fun deliver(paths: List<String>) {
        if (dartReady) {
            channel?.invokeMethod("onSharedVcards", paths)
            Log.i(TAG, "shared vCard: delivered to Dart")
        } else {
            synchronized(pendingPaths) { pendingPaths.addAll(paths) }
            Log.i(TAG, "shared vCard: queued until Dart is ready")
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

        val mime = source.type
            ?.substringBefore(';')
            ?.trim()
            ?.lowercase(Locale.ROOT)
        if (mime != null && mimeTypes.contains(mime)) return true

        val clipDescription = source.clipData?.description
        if (clipDescription != null &&
            mimeTypes.any { clipDescription.hasMimeType(it) }
        ) {
            return true
        }

        val uri = source.data ?: sharedUris(source).firstOrNull()
        val name = uri?.lastPathSegment?.lowercase(Locale.ROOT) ?: ""
        if (name.endsWith(".vcf") || name.endsWith(".vcard")) return true

        val text = source.getStringExtra(Intent.EXTRA_TEXT)
        return text?.contains("BEGIN:VCARD", ignoreCase = true) == true
    }

    private fun sharedUris(source: Intent): List<Uri> {
        val result = mutableListOf<Uri>()

        // EXTRA_STREAM бывает Uri, строкой пути или списком (даже для
        // ACTION_SEND некоторые приложения кладут ArrayList).
        when (val stream = source.extras?.get(Intent.EXTRA_STREAM)) {
            is Uri -> result.add(stream)
            is String -> parseUri(stream)?.let { result.add(it) }
            is Iterable<*> -> {
                for (item in stream) {
                    when (item) {
                        is Uri -> result.add(item)
                        is String -> parseUri(item)?.let { result.add(it) }
                    }
                }
            }
        }

        // ACTION_VIEW передаёт файл в data.
        source.data?.let { result.add(it) }

        // Иногда всё лежит только в clipData.
        source.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { result.add(it) }
            }
        }

        return result.distinct()
    }

    private fun parseUri(value: String): Uri? {
        if (value.isBlank()) return null
        val uri = Uri.parse(value)
        return if (uri.scheme == null) Uri.fromFile(File(value)) else uri
    }

    private fun copyToCache(
        context: Context,
        uris: List<Uri>,
        text: String?,
    ): List<String> {
        val dir = File(context.cacheDir, sharedDirName)
        if (!dir.exists() && !dir.mkdirs()) {
            Log.w(TAG, "shared vCard: cannot create ${dir.absolutePath}")
            return emptyList()
        }
        val stamp = System.nanoTime()
        val paths = mutableListOf<String>()

        uris.forEachIndexed { index, uri ->
            val target = File(dir, "shared_${stamp}_$index.vcf")
            try {
                // file:// из файлового менеджера читаем напрямую:
                // ContentResolver не всегда умеет открывать такие URI.
                val input = if (uri.scheme == "file" || uri.scheme == null) {
                    uri.path?.let { File(it).inputStream() }
                } else {
                    context.contentResolver.openInputStream(uri)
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
            } catch (e: Exception) {
                Log.w(TAG, "shared vCard: cannot copy $uri", e)
                target.delete()
            }
        }

        if (paths.isEmpty() &&
            !text.isNullOrBlank() &&
            text.contains("BEGIN:VCARD", ignoreCase = true)
        ) {
            val target = File(dir, "shared_${stamp}.vcf")
            try {
                target.writeText(text, Charsets.UTF_8)
                paths.add(target.absolutePath)
            } catch (e: Exception) {
                Log.w(TAG, "shared vCard: cannot write EXTRA_TEXT", e)
                target.delete()
            }
        }

        return paths
    }
}
