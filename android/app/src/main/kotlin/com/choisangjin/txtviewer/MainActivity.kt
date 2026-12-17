package com.choisangjin.txtviewer

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import android.provider.DocumentsContract
import android.net.Uri
import android.os.CancellationSignal
import android.util.AtomicFile
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ExecutorService

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var pendingPick: MethodChannel.Result? = null
    private var backupExport: String? = null
    private var previewUri: Uri? = null
    private var reading = false
    private val io = Executors.newSingleThreadExecutor()
    private val folderIo = Executors.newSingleThreadExecutor()
    private val pickRequest = 4201
    private val folderRequest = 4202
    private val deleteRequest = 4205
    private var pendingDeletion: OriginalDocument? = null

    private data class OriginalDocument(val id: String, val uri: Uri?, val name: String)

    private fun originalDocument(args: Map<*, *>) = OriginalDocument(
        args["id"] as String,
        (args["sourceUri"] as String?)?.let(Uri::parse),
        args["name"] as String
    )
    private var expectedFolder: String? = null
    private var folderScan: CancellationSignal? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Remove only the obsolete v1.6.1 private copy, never the picked document.
        io.execute { File(noBackupFilesDir, "MemomentKkukkukk.font").delete() }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "txt_viewer/storage")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setReading" -> { reading = call.arguments == true; result.success(null) }
                "display" -> {
                    val attrs = window.attributes
                    attrs.screenBrightness = (call.argument<Double>("brightness") ?: -1.0).toFloat()
                    window.attributes = attrs
                    val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.argument<Boolean>("awake") == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                "records", "selectPreview" -> {
                    if (pendingPick != null) { result.error("BUSY", "선택기가 열려 있습니다.", null); return@setMethodCallHandler }
                    val preview = call.method == "selectPreview"
                    backupExport = call.arguments as? String
                    pendingPick = result
                    try {
                        startActivityForResult(Intent(if (backupExport == null) Intent.ACTION_OPEN_DOCUMENT else Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = if (preview) "*/*" else "application/json"
                            if (backupExport != null) putExtra(Intent.EXTRA_TITLE, "goyo-records.json")
                        }, if (preview) 4204 else 4203)
                    } catch (e: Exception) {
                        pendingPick = null; backupExport = null
                        result.error("PICKER", "선택기를 열 수 없습니다.", null)
                    }
                }
                "preview" -> background(result) {
                    val uri = requireNotNull(previewUri)
                    val encoding = call.argument<String>("encoding")
                    if (call.argument<Boolean>("apply") == true) importDocument(uri, encoding)
                    else {
                        val tmp = File.createTempFile("preview", ".txt", cacheDir)
                        try {
                            TextDecoder.convert({ requireNotNull(contentResolver.openInputStream(uri)) }, tmp, encoding, true)
                            tmp.readText().take(500)
                        } finally { tmp.delete() }
                    }
                }
                "removeCopy" -> background(result) {
                    val id = call.arguments as String
                    require(id.matches(Regex("[a-f0-9-]{36}")))
                    val copy = File(filesDir, "books/$id.txt")
                    check(!copy.exists() || copy.delete())
                    null
                }
                "pickBook" -> {
                    if (pendingPick != null) {
                        result.error("BUSY", "파일 선택기가 이미 열려 있습니다.", null)
                    } else {
                        pendingPick = result
                        try {
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("text/plain", "application/octet-stream"))
                            }, pickRequest)
                        } catch (e: Exception) {
                            pendingPick = null
                            result.error("PICKER", "문서 선택기를 열 수 없습니다.", null)
                        }
                    }
                }
                "pickFolder" -> pickFolder(result, null)
                "authorizeFolder" -> pickFolder(result, call.arguments as String)
                "deleteDocument" -> background(result) {
                    val args = call.arguments as Map<*, *>
                    FolderStorage(this).delete(Uri.parse(args["treeUri"] as String),
                        Uri.parse(args["documentUri"] as String), args["expectedName"] as String)
                    null
                }
                "deleteRecentOriginal" -> background(result) {
                    val original = originalDocument(call.arguments as Map<*, *>)
                    val uri = original.uri
                    val storage = FolderStorage(this)
                    when {
                        uri == null -> ""
                        DocumentsContract.isTreeUri(uri) -> {
                            val tree = DocumentsContract.buildTreeDocumentUri(
                                requireNotNull(uri.authority), DocumentsContract.getTreeDocumentId(uri))
                            val hasWrite = contentResolver.persistedUriPermissions.any {
                                it.uri == tree && it.isWritePermission
                            } && storage.writable(uri)
                            if (hasWrite) {
                                storage.delete(tree, uri, original.name)
                                null
                            } else tree.toString()
                        }
                        storage.writable(uri) -> {
                            storage.deleteSelectedDocument(uri, original.name)
                            null
                        }
                        else -> ""
                    }
                }
                "selectOriginalToDelete" -> {
                    if (pendingPick != null) {
                        result.error("BUSY", "파일 선택기가 이미 열려 있습니다.", null)
                    } else {
                        pendingDeletion = originalDocument(call.arguments as Map<*, *>)
                        pendingPick = result
                        try {
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                                type = "*/*"
                            }, deleteRequest)
                        } catch (e: Exception) {
                            pendingPick = null
                            pendingDeletion = null
                            result.error("PICKER", "문서 선택기를 열 수 없습니다.", null)
                        }
                    }
                }
                "listFolder" -> {
                    folderScan?.cancel()
                    val signal = CancellationSignal()
                    folderScan = signal
                    val args = call.arguments as Map<*, *>
                    background(result, folderIo) {
                        FolderStorage(this).list(
                            Uri.parse(args["treeUri"] as String),
                            (args["parentUri"] as String?)?.let { Uri.parse(it) },
                            args["query"] as String? ?: "", signal, (args["factor"] as? Int ?: 1).coerceIn(1, 5)
                        )
                    }
                }
                "cancelFolderScan" -> { folderScan?.cancel(); result.success(null) }
                "releaseFolder" -> background(result) {
                    val uri = Uri.parse(call.arguments as String)
                    val permission = contentResolver.persistedUriPermissions.firstOrNull { it.uri == uri }
                    if (permission != null) {
                        val flags = (if (permission.isReadPermission) Intent.FLAG_GRANT_READ_URI_PERMISSION else 0) or
                            (if (permission.isWritePermission) Intent.FLAG_GRANT_WRITE_URI_PERMISSION else 0)
                        try { contentResolver.releasePersistableUriPermission(uri, flags) }
                        catch (_: SecurityException) { /* Already revoked. */ }
                    }
                    null
                }
                "importDocument" -> background(result) {
                    importDocument(Uri.parse(call.arguments as String))
                }
                "loadPageIndex" -> background(result) {
                    val args = call.arguments as Map<*, *>
                    PageIndexStore(File(filesDir, "books"), File(cacheDir, "page-index")).load(
                        args["bookId"] as String, pageLayout(args["layout"] as String))
                }
                "savePageIndex" -> background(result) {
                    val args = call.arguments as Map<*, *>
                    val raw = args["ends"] as IntArray
                    require(raw.size <= 500000)
                    PageIndexStore(File(filesDir, "books"), File(cacheDir, "page-index")).save(
                        args["bookId"] as String, pageLayout(args["layout"] as String), args["token"] as String,
                        raw)
                    null
                }
                "readBook" -> background(result) {
                    val id = call.arguments as String
                    require(id.matches(Regex("[a-f0-9-]{36}"))) { "잘못된 파일 ID" }
                    File(filesDir, "books/$id.txt").absolutePath
                }
                "loadState", "backupState" -> background(result) {
                    val file = AtomicFile(File(filesDir, if (call.method == "loadState") "library.json" else "previous.json"))
                    try { file.openRead().bufferedReader(Charsets.UTF_8).use { it.readText() } }
                    catch (e: java.io.FileNotFoundException) {
                        if (call.method == "loadState" && File(filesDir, "previous.json").exists()) throw e
                        null
                    }
                }
                "saveState" -> background(result) {
                    val file = AtomicFile(File(filesDir, "library.json"))
                    val old = try { file.readFully() } catch (_: java.io.FileNotFoundException) { null }
                    if (old != null && runCatching {
                        val obj = org.json.JSONObject(String(old, Charsets.UTF_8))
                        obj.has("books") && obj.has("settings")
                    }.getOrDefault(false) && call.argument<Boolean>("recovering") != true) {
                        val backup = AtomicFile(File(filesDir, "previous.json"))
                        val out = backup.startWrite()
                        try { out.write(old); backup.finishWrite(out) }
                        catch (e: Exception) { backup.failWrite(out); throw e }
                    }
                    val stream = file.startWrite()
                    try {
                        stream.write(requireNotNull(call.argument<String>("raw")).toByteArray(Charsets.UTF_8))
                        file.finishWrite(stream)
                    } catch (e: Exception) { file.failWrite(stream); throw e }
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    // Cache validity follows layout/font revisions and system font environment, not app releases.
    private fun pageLayout(layout: String): String =
        "layout-cache-v2/${android.os.Build.FINGERPRINT}/$layout"

    private fun pickFolder(result: MethodChannel.Result, expected: String?) {
        if (pendingPick != null) { result.error("BUSY", "선택기가 이미 열려 있습니다.", null); return }
        pendingPick = result
        expectedFolder = expected
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                if (expected != null && android.os.Build.VERSION.SDK_INT >= 26) {
                    val tree = Uri.parse(expected)
                    putExtra(DocumentsContract.EXTRA_INITIAL_URI, DocumentsContract.buildDocumentUriUsingTree(
                        tree, DocumentsContract.getTreeDocumentId(tree)))
                }
            }, folderRequest)
        } catch (e: Exception) {
            pendingPick = null; expectedFolder = null
            result.error("PICKER", "폴더 선택기를 열 수 없습니다.", null)
        }
    }

    private fun background(result: MethodChannel.Result, executor: ExecutorService = io, block: () -> Any?) {
        executor.execute {
            try { val value = block(); runOnUiThread { result.success(value) } }
            catch (e: Exception) {
                runOnUiThread { result.error("FILE_ERROR", e.message ?: "파일 처리 실패", null) }
            }
        }
    }

    override fun onDestroy() {
        folderScan?.cancel()
        folderIo.shutdown()
        super.onDestroy()
    }

    @Deprecated("Activity result API required by FlutterActivity compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in pickRequest..deleteRequest) return
        val result = pendingPick ?: return
        pendingPick = null
        val expected = expectedFolder
        expectedFolder = null
        val export = backupExport
        backupExport = null
        val deletion = pendingDeletion
        pendingDeletion = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { result.success(null); return }
        background(result) {
            if (requestCode == deleteRequest) {
                val original = requireNotNull(deletion)
                require(if (original.uri == null) documentId(uri) == original.id else uri == original.uri) {
                    "최근 이력의 원본과 다른 파일입니다. 같은 파일을 다시 선택해 주세요."
                }
                FolderStorage(this).deleteSelectedDocument(uri, original.name)
                true
            } else if (requestCode == 4204) {
                previewUri = uri
                displayName(uri, "문서")
            } else if (requestCode == 4203) {
                if (export != null) {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(export.toByteArray()) }
                    "ok"
                } else {
                    requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use { reader ->
                        val text = StringBuilder()
                        val buffer = CharArray(8192)
                        while (true) {
                            val n = reader.read(buffer)
                            if (n < 0) break
                            require(text.length + n <= 8 * 1024 * 1024)
                            text.append(buffer, 0, n)
                        }
                        text.toString()
                    }
                }
            } else if (requestCode == folderRequest) {
                require(expected == null || uri.toString() == expected) { "같은 즐겨찾기 폴더를 선택해 주세요." }
                val flags = ((data?.flags ?: 0) and
                    (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
                require((flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0) { "폴더 읽기 권한을 허용해 주세요." }
                contentResolver.takePersistableUriPermission(uri, flags)
                check(expected == null || (flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION) != 0) { "폴더 쓰기 권한이 허용되지 않았습니다." }
                val document = DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
                val name = displayName(document, "즐겨찾기 폴더")
                mapOf("uri" to uri.toString(), "name" to name)
            } else {
                importDocument(uri)
            }
        }
    }

    private fun displayName(uri: Uri, fallback: String): String {
        return contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) ?: fallback else fallback
        } ?: fallback
    }

    private fun documentId(uri: Uri) =
        UUID.nameUUIDFromBytes(uri.toString().toByteArray(Charsets.UTF_8)).toString()

    private fun importDocument(uri: Uri, encoding: String? = null): Map<String, Any> {
        val name = displayName(uri, "이름 없는 이야기.txt")
        require(name.endsWith(".txt", ignoreCase = true)) { "TXT 파일을 선택해 주세요." }
        val id = documentId(uri)
        val folder = File(filesDir, "books").apply { mkdirs() }
        val tmp = File.createTempFile("import", ".tmp", folder)
        val target = File(folder, "$id.txt")
        try {
            TextDecoder.convert({ requireNotNull(contentResolver.openInputStream(uri)) }, tmp, encoding)
            android.system.Os.rename(tmp.absolutePath, target.absolutePath)
        } finally { tmp.delete() }
        return mapOf("id" to id, "name" to name, "path" to target.absolutePath, "sourceUri" to uri.toString())
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (reading && (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || event.keyCode == KeyEvent.KEYCODE_VOLUME_UP)) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                channel.invokeMethod("volume", if (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) "next" else "previous")
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }
}
