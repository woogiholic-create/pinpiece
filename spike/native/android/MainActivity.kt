// flutter create --org dev.pinpiece --project-name spike . 로 만든 뒤
// android/app/src/main/kotlin/dev/pinpiece/spike/MainActivity.kt 를 이 파일로 바꾼다.
package dev.pinpiece.spike

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingAction: (() -> Any?)? = null

    companion object {
        private const val CHANNEL = "pinpiece/storage"
        private const val REQ_PICK_TREE = 7001
        private const val REQ_CONSENT = 7002
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                "pickTree" -> {
                    if (!claim(result)) return
                    @Suppress("DEPRECATION")
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), REQ_PICK_TREE)
                }
                // 예전에 고른 폴더 권한이 아직 살아 있는지. 살아 있으면 다시 고르지 않는다.
                "hasTreePermission" -> {
                    val tree = Uri.parse(call.argument<String>("treeUri")!!)
                    result.success(contentResolver.persistedUriPermissions.any {
                        it.uri == tree && it.isReadPermission && it.isWritePermission
                    })
                }
                // "미디어 관리" 특별 권한(Android 12+). 켜 두면 이동·휴지통 때 확인 창이 뜨지 않는다.
                "canManageMedia" -> result.success(canManageMedia())
                "openManageMediaSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        startActivity(Intent(Settings.ACTION_REQUEST_MANAGE_MEDIA, Uri.parse("package:$packageName")))
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "copyToAppFolder" -> {
                    val id = call.argument<String>("id")!!.toLong()
                    val rel = call.argument<String>("relativePath")!!
                    result.success(copyToAppFolder(id, rel)?.toString())
                }
                "copyToTree" -> {
                    val id = call.argument<String>("id")!!.toLong()
                    val tree = Uri.parse(call.argument<String>("treeUri")!!)
                    val segments = call.argument<List<String>>("segments")!!
                    result.success(copyToTree(id, tree, segments)?.toString())
                }
                "writeTextToTree" -> {
                    val tree = Uri.parse(call.argument<String>("treeUri")!!)
                    val segments = call.argument<List<String>>("segments")!!
                    val name = call.argument<String>("name")!!
                    val text = call.argument<String>("text")!!
                    result.success(writeTextToTree(tree, segments, name, text)?.toString())
                }
                "moveInMediaStore" -> {
                    val ids = call.argument<List<String>>("ids")!!.map { it.toLong() }
                    val rel = call.argument<String>("relativePath")!!
                    withConsent(ids, result, trash = false) { moveAll(ids, rel) }
                }
                "moveGroups" -> {
                    // 폴더 이름 바꾸기: 여러 폴더의 사진을 각자 새 경로로. 확인 창은 한 번만.
                    val groups = call.argument<Map<String, List<String>>>("groups")!!
                        .mapValues { e -> e.value.map { it.toLong() } }
                    val all = groups.values.flatten()
                    withConsent(all, result, trash = false) { groups.entries.sumOf { moveAll(it.value, it.key) } }
                }
                "trash" -> {
                    val ids = call.argument<List<String>>("ids")!!.map { it.toLong() }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && canManageMedia()) {
                        // 확인 창 없이 직접 휴지통으로
                        val v = ContentValues().apply { put(MediaStore.MediaColumns.IS_TRASHED, 1) }
                        result.success(ids.sumOf { contentResolver.update(imageUri(it), v, null, null) })
                    } else {
                        withConsent(ids, result, trash = true) { ids.size }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("storage_error", e.message, null)
        }
    }

    private fun canManageMedia(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && MediaStore.canManageMedia(this)

    private fun claim(result: MethodChannel.Result): Boolean {
        if (pendingResult != null) {
            result.error("busy", "another system dialog is open", null)
            return false
        }
        pendingResult = result
        return true
    }

    /** Android 11+ 에서 다른 앱 사진을 바꾸거나 휴지통에 넣기 전에 시스템 확인 창을 띄운다. */
    private fun withConsent(ids: List<Long>, result: MethodChannel.Result, trash: Boolean, action: () -> Any?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            // Android 10 은 RecoverableSecurityException 경로가 필요하다. 확인용 앱에서는 그대로 시도.
            result.success(action())
            return
        }
        if (!trash && canManageMedia()) {
            // "미디어 관리" 권한이 있으면 매번 묻지 않는다.
            result.success(action())
            return
        }
        if (!claim(result)) return
        val uris = ids.map { imageUri(it) }
        val pi: PendingIntent = if (trash) {
            MediaStore.createTrashRequest(contentResolver, uris, true)
        } else {
            MediaStore.createWriteRequest(contentResolver, uris)
        }
        pendingAction = action
        @Suppress("DEPRECATION")
        startIntentSenderForResult(pi.intentSender, REQ_CONSENT, null, 0, 0, 0)
    }

    @Deprecated("FlutterActivity still routes results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        val result = pendingResult ?: return
        when (requestCode) {
            REQ_PICK_TREE -> {
                pendingResult = null
                val uri = data?.data
                if (resultCode == Activity.RESULT_OK && uri != null) {
                    contentResolver.takePersistableUriPermission(
                        uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                    result.success(uri.toString())
                } else {
                    result.success(null)
                }
            }
            REQ_CONSENT -> {
                val action = pendingAction
                pendingResult = null
                pendingAction = null
                if (resultCode == Activity.RESULT_OK && action != null) {
                    try {
                        result.success(action())
                    } catch (e: Exception) {
                        result.error("storage_error", e.message, null)
                    }
                } else {
                    result.success(null) // 사용자가 거절
                }
            }
        }
    }

    private fun imageUri(id: Long): Uri =
        ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)

    /** 위치 정보를 지우지 않은 원본. ACCESS_MEDIA_LOCATION 이 없으면 복사본에서 GPS 가 빠진다. */
    private fun originalUri(id: Long): Uri {
        val u = imageUri(id)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) == PackageManager.PERMISSION_GRANTED
        ) MediaStore.setRequireOriginal(u) else u
    }

    private fun nameAndMime(uri: Uri): Pair<String, String> {
        contentResolver.query(
            uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.MIME_TYPE), null, null, null
        )?.use { c ->
            if (c.moveToFirst()) return Pair(c.getString(0) ?: "photo.jpg", c.getString(1) ?: "image/jpeg")
        }
        return Pair("photo.jpg", "image/jpeg")
    }

    private fun copyStream(from: Uri, to: Uri) {
        val input = contentResolver.openInputStream(from) ?: throw IllegalStateException("cannot read $from")
        input.use { inp ->
            val out = contentResolver.openOutputStream(to) ?: throw IllegalStateException("cannot write $to")
            out.use { inp.copyTo(it) }
        }
    }

    /** 앱 폴더(Pictures/여행사진/...)로 복사. 앱이 만든 파일이라 저장소 권한이 필요 없다. */
    private fun copyToAppFolder(id: Long, relativePath: String): Uri? {
        val (name, mime) = nameAndMime(imageUri(id))
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val dst = contentResolver.insert(collection, values) ?: return null
        try {
            copyStream(originalUri(id), dst)
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(dst, values, null, null)
            return dst
        } catch (e: Exception) {
            contentResolver.delete(dst, null, null)
            throw e
        }
    }

    /** 경로만 바꿔 이동. 다른 앱 사진은 withConsent 로 허락받은 뒤에 불린다. */
    private fun moveAll(ids: List<Long>, relativePath: String): Int {
        var moved = 0
        for (id in ids) {
            val v = ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath) }
            moved += contentResolver.update(imageUri(id), v, null, null)
        }
        return moved
    }

    /** 사용자가 고른 폴더(SAF) 안에 하위 폴더를 만들고 복사. */
    private fun copyToTree(id: Long, tree: Uri, segments: List<String>): Uri? {
        var dir = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (seg in segments) dir = findOrCreateDir(tree, dir, seg)
        val (name, mime) = nameAndMime(imageUri(id))
        val target = DocumentsContract.createDocument(contentResolver, dir, mime, name) ?: return null
        copyStream(originalUri(id), target)
        return target
    }

    /**
     * 고른 폴더(SAF) 안의 방문 폴더에 텍스트 파일(여행기록.txt)을 쓴다. 같은 이름이 있으면 덮어쓴다.
     * 앱 폴더(Pictures/...)에는 MediaStore 가 사진·영상 외 파일을 받지 않아 쓸 수 없다.
     */
    private fun writeTextToTree(tree: Uri, segments: List<String>, name: String, text: String): Uri? {
        var dir = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (seg in segments) dir = findOrCreateDir(tree, dir, seg)
        val existing = findChild(tree, dir, name)
        val target = existing
            ?: DocumentsContract.createDocument(contentResolver, dir, "text/plain", name)
            ?: return null
        contentResolver.openOutputStream(target, "wt")?.use { it.write(text.toByteArray(Charsets.UTF_8)) }
        return target
    }

    private fun findChild(tree: Uri, parent: Uri, name: String): Uri? {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(parent))
        contentResolver.query(
            children,
            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null, null, null
        )?.use { c ->
            while (c.moveToNext()) {
                if (c.getString(1) == name) return DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0))
            }
        }
        return null
    }

    private fun findOrCreateDir(tree: Uri, parent: Uri, name: String): Uri {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(parent))
        contentResolver.query(
            children,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE
            ),
            null, null, null
        )?.use { c ->
            while (c.moveToNext()) {
                if (c.getString(1) == name && c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                    return DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0))
                }
            }
        }
        return DocumentsContract.createDocument(contentResolver, parent, DocumentsContract.Document.MIME_TYPE_DIR, name)
            ?: throw IllegalStateException("cannot create folder $name")
    }
}
