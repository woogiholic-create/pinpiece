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
import android.os.Environment
import android.media.MediaScannerConnection
import android.media.MediaMetadataRetriever
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import android.os.SystemClock
import android.os.Bundle
import android.app.ActivityOptions
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingAction: (() -> Any?)? = null
    private var consentStarted = 0L
    private var consentCount = 0
    private var lastConsent = ""
    private var billing: PlayBilling? = null

    companion object {
        private const val CHANNEL = "pinpiece/storage"
        private const val REQ_PICK_TREE = 7001
        private const val REQ_CONSENT = 7002
        private const val EXT_AUTH = "com.android.externalstorage.documents"
    }

    /** 이유 코드가 있는 실패(화면에 이유를 보여 주려고). */
    private class StorageFail(val code: String, msg: String) : Exception(msg)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(call, result) }
        // 구글 플레이 결제(평생이용권). PlayBilling.kt
        billing = PlayBilling(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                "mediaDates" -> {
                    // 시험용: 사진·동영상마다 이름·폴더·촬영 시각·추가 시각·수정 시각(갤러리가 정렬에 쓰는 값).
                    result.success(mediaDates())
                }
                "videoMeta" -> {
                    // 동영상 안의 위치(ISO 6709)와 날짜. 사진 위치 권한이 있으면 원본에서 읽어 위치가 지워지지 않는다.
                    val key = call.argument<String>("id")!!
                    val r = MediaMetadataRetriever()
                    try {
                        r.setDataSource(this, originalUri(key))
                        result.success(mapOf(
                            "location" to r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_LOCATION),
                            "date" to r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DATE)
                        ))
                    } catch (e: Exception) {
                        result.success(null)
                    } finally {
                        try { r.release() } catch (_: Exception) {}
                    }
                }
                "keepScreenOn" -> {
                    // 정리하는 동안 화면이 꺼져 작업이 멈추지 않게(뮤즈 #37 K-2). 끝나면 꼭 끈다.
                    if (call.argument<Boolean>("on") == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                "pickTree" -> {
                    if (!claim(result)) return
                    @Suppress("DEPRECATION")
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), REQ_PICK_TREE)
                }
                // 폴더 이름 바꾸기 전에 그 폴더가 들어 있는 곳의 접근을 묻는다. 고를 폴더 화면을 그 자리에서 연다.
                "pickTreeAt" -> {
                    if (!claim(result)) return
                    val rel = call.argument<String>("rel")!!.trim('/')
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        i.putExtra(
                            DocumentsContract.EXTRA_INITIAL_URI,
                            DocumentsContract.buildDocumentUri(EXT_AUTH, "primary:$rel")
                        )
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, REQ_PICK_TREE)
                }
                // 폴더째 이름 바꾸기(SAF). 사진·동영상·다른 파일이 모두 함께 간다. DCIM·Pictures 밖 폴더도 된다.
                // 허락받은 폴더가 없으면 need_tree(메시지: 허락받을 폴더 경로).
                "renameDir" -> {
                    val rel = call.argument<String>("rel")!!.trim('/')
                    val newName = call.argument<String>("newName")!!
                    Thread {
                        try {
                            val out = renameDir(rel, newName)
                            runOnUiThread { result.success(out) }
                        } catch (e: StorageFail) {
                            runOnUiThread { result.error(e.code, e.message, null) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("rename_failed", "${e.javaClass.simpleName}: ${e.message}", null) }
                        }
                    }.start()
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
                    val key = call.argument<String>("id")!!
                    val rel = call.argument<String>("relativePath")!!
                    result.success(copyToAppFolder(key, rel))
                }
                "copyToTree" -> {
                    val key = call.argument<String>("id")!!
                    val tree = Uri.parse(call.argument<String>("treeUri")!!)
                    val segments = call.argument<List<String>>("segments")!!
                    result.success(copyToTree(key, tree, segments)?.toString())
                }
                "writeTextToTree" -> {
                    val tree = Uri.parse(call.argument<String>("treeUri")!!)
                    val segments = call.argument<List<String>>("segments")!!
                    val name = call.argument<String>("name")!!
                    val text = call.argument<String>("text")!!
                    result.success(writeTextToTree(tree, segments, name, text)?.toString())
                }
                "moveInMediaStore" -> {
                    val uris = call.argument<List<String>>("ids")!!.map { mediaUri(it) }
                    val rel = call.argument<String>("relativePath")!!
                    withConsent(uris, result, trash = false) { moveAll(uris, rel) }
                }
                "moveGroups" -> {
                    // 폴더 이름 바꾸기: 여러 폴더의 사진·동영상을 각자 새 경로로. 확인 창은 한 번만.
                    // 동영상 id 는 앞에 "v" 가 붙어 온다.
                    val groups = call.argument<Map<String, List<String>>>("groups")!!
                        .mapValues { e -> e.value.map { mediaUri(it) } }
                    val all = groups.values.flatten()
                    // 한 묶음이 실패해도(예: 사진을 둘 수 없는 폴더) 다른 묶음은 옮긴다. 하나도 못 옮겼을 때만 오류.
                    withConsent(all, result, trash = false) {
                        var firstError: Exception? = null
                        val n = groups.entries.sumOf {
                            try {
                                moveAll(it.value, it.key)
                            } catch (e: Exception) {
                                if (firstError == null) firstError = e
                                0
                            }
                        }
                        if (n == 0 && firstError != null) throw firstError!!
                        n
                    }
                }
                // 마지막 허용 창 결과(문제 찾기용 기록): 결과 코드, 걸린 시간, 묶음 크기
                "lastConsent" -> result.success(lastConsent)
                "listFolder" -> {
                    // 폴더(RELATIVE_PATH) 안 사진·동영상을 MediaStore 에서 바로 센다. 크기 정보가 비어 있어
                    // 사진 목록(photo_manager)에서 빠지는 파일까지 찾는다. 사진은 id, 동영상은 "v"+id.
                    result.success(listFolder(call.argument<String>("relativePath")!!))
                }
                "trash" -> {
                    val uris = call.argument<List<String>>("ids")!!.map { mediaUri(it) }
                    // "미디어 관리" 권한이 있어도 직접 바꾸면 거부된다. 요청을 거치되, 권한이 있으면 시스템이 창을 띄우지 않는다.
                    withConsent(uris, result, trash = true) { uris.size }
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
    private fun withConsent(uris: List<Uri>, result: MethodChannel.Result, trash: Boolean, action: () -> Any?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            // Android 10 은 RecoverableSecurityException 경로가 필요하다. 확인용 앱에서는 그대로 시도.
            Thread {
                try {
                    val out = action()
                    runOnUiThread { result.success(out) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("storage_error", e.message, null) }
                }
            }.start()
            return
        }
        // "미디어 관리" 권한이 있으면 아래 요청이 확인 창 없이 바로 허락된다(직접 바꾸면 거부됨).
        if (!claim(result)) return
        val pi: PendingIntent = try {
            if (trash) MediaStore.createTrashRequest(contentResolver, uris, true)
            else MediaStore.createWriteRequest(contentResolver, uris)
        } catch (e: Exception) {
            pendingResult = null
            lastConsent = "request failed ${e.javaClass.simpleName} n=${uris.size}"
            result.error("consent_failed", e.message, null)
            return
        }
        pendingAction = action
        consentStarted = SystemClock.elapsedRealtime()
        consentCount = uris.size
        // Android 14+ 는 보내는 쪽(우리 앱)이 허락하지 않으면 시스템 확인 창(MediaProvider)이
        // 뜨지 않고 바로 취소로 돌아올 수 있다. 화면에 떠 있는 동안 창을 띄우도록 허락한다.
        val opts: Bundle? = when {
            Build.VERSION.SDK_INT >= 36 -> ActivityOptions.makeBasic()
                .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE)
                .toBundle()
            Build.VERSION.SDK_INT >= 34 -> ActivityOptions.makeBasic()
                .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                .toBundle()
            else -> null
        }
        try {
            @Suppress("DEPRECATION")
            startIntentSenderForResult(pi.intentSender, REQ_CONSENT, null, 0, 0, 0, opts)
        } catch (e: Exception) {
            pendingResult = null
            pendingAction = null
            lastConsent = "start failed ${e.javaClass.simpleName} n=${uris.size}"
            result.error("consent_failed", e.message, null)
        }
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
                lastConsent = "code=$resultCode ms=${SystemClock.elapsedRealtime() - consentStarted} n=$consentCount"
                val action = pendingAction
                pendingResult = null
                pendingAction = null
                if (resultCode == Activity.RESULT_OK && action != null) {
                    // 옮긴 뒤 시각을 되돌리고 다시 읽게 하는 데 시간이 걸릴 수 있어 화면 스레드 밖에서 한다.
                    Thread {
                        try {
                            val out = action()
                            runOnUiThread { result.success(out) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("storage_error", e.message, null) }
                        }
                    }.start()
                } else {
                    result.success(null) // 사용자가 거절
                }
            }
        }
    }

    private fun imageUri(id: Long): Uri =
        ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)

    /** "123" 은 사진, "v123" 은 동영상. */
    private fun mediaUri(key: String): Uri =
        if (key.startsWith("v")) ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, key.substring(1).toLong())
        else imageUri(key.toLong())

    /** 위치 정보를 지우지 않은 원본. ACCESS_MEDIA_LOCATION 이 없으면 복사본에서 GPS 가 빠진다. */
    private fun originalUri(key: String): Uri {
        val u = mediaUri(key)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) == PackageManager.PERMISSION_GRANTED
        ) MediaStore.setRequireOriginal(u) else u
    }

    /** 실제 파일 크기(바이트). MediaStore 의 SIZE 칸은 방금 만든 파일에서 비어 있거나 늦게 채워질 수 있어 파일을 직접 연다. */
    private fun sizeOf(uri: Uri): Long = try {
        contentResolver.openFileDescriptor(uri, "r")?.use { it.statSize } ?: -1L
    } catch (_: Exception) {
        -1L
    }

    /** [relativePath] 폴더에 이름과 크기가 같은 파일이 있으면 그 주소. 크기를 모르면 찾지 않는다. */
    private fun existingCopy(key: String, relativePath: String, name: String, size: Long): Uri? {
        if (size <= 0) return null
        val rel = if (relativePath.endsWith("/")) relativePath else "$relativePath/"
        val collection = if (key.startsWith("v")) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val sel = "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?"
        try {
            contentResolver.query(collection, arrayOf(MediaStore.MediaColumns._ID), sel, arrayOf(rel, name), null)?.use { c ->
                while (c.moveToNext()) {
                    val u = ContentUris.withAppendedId(collection, c.getLong(0))
                    if (sizeOf(u) == size) return u
                }
            }
        } catch (_: Exception) {
        }
        return null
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
    private fun copyToAppFolder(key: String, relativePath: String): String? {
        val (name, mime) = nameAndMime(mediaUri(key))
        val srcSize = sizeOf(mediaUri(key))
        // 같은 폴더에 같은 이름·같은 크기 파일이 이미 있으면 다시 복사하지 않는다(다시 정리해도 "(1)" 사본이 생기지 않게).
        // "exists:" 로 알려 되돌리기가 원래 있던 파일을 지우지 않게 한다.
        existingCopy(key, relativePath, name, srcSize)?.let { return "exists:$it" }
        // 원본의 촬영 시각·파일 수정 시각. 복사본에 그대로 넣어 갤러리 '최근 항목' 순서가 바뀌지 않게 한다.
        val srcTimes = timesOf(mediaUri(key))
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
            if (srcTimes.taken > 0) put(MediaStore.MediaColumns.DATE_TAKEN, srcTimes.taken)
        }
        // 동영상은 동영상 목록에 넣는다(Pictures/ 아래도 받는다).
        val collection = if (key.startsWith("v")) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        else MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val dst = contentResolver.insert(collection, values) ?: return null
        try {
            copyStream(originalUri(key), dst)
            // 다 써졌는지 크기로 확인한다(원본 크기를 알 때만). 모자라면 지우고 실패로 돌려준다.
            if (srcSize > 0) {
                val written = contentResolver.openFileDescriptor(dst, "r")?.use { it.statSize } ?: -1L
                if (written != srcSize) throw IllegalStateException("short copy $written/$srcSize")
            }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(dst, values, null, null)
            keepTimes(listOf(dst to srcTimes))
            return dst.toString()
        } catch (e: Exception) {
            contentResolver.delete(dst, null, null)
            throw e
        }
    }

    /** 갤러리가 정렬에 쓰는 시각들. taken 은 ms, fileMs 는 실제 파일의 수정 시각(ms). */
    private data class Times(val taken: Long, val modifiedSec: Long, val fileMs: Long, val path: String?)

    private fun timesOf(uri: Uri): Times {
        try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DATE_TAKEN, MediaStore.MediaColumns.DATE_MODIFIED, MediaStore.MediaColumns.DATA),
                null, null, null
            )?.use { c ->
                if (c.moveToFirst()) {
                    val path = c.getString(2)
                    val fileMs = try { if (path != null) java.io.File(path).lastModified() else 0L } catch (_: Exception) { 0L }
                    return Times(if (c.isNull(0)) 0L else c.getLong(0), c.getLong(1), fileMs, path)
                }
            }
        } catch (_: Exception) {
        }
        return Times(0L, 0L, 0L, null)
    }

    /**
     * 옮기거나 복사한 파일들의 시각을 원래대로 맞춘다. 파일 수정 시각을 되돌리고(앱이 쓸 수 있는 파일일 때)
     * MediaStore 에 다시 읽게 한 뒤, 촬영 시각이 비었거나 달라졌으면 다시 넣는다.
     * 다시 읽기가 촬영 시각을 지울 수 있어 촬영 시각은 마지막에 넣는다. 못 맞춰도 정리는 그대로 성공으로 둔다.
     */
    private fun keepTimes(items: List<Pair<Uri, Times>>) {
        if (items.isEmpty()) return
        val rescan = ArrayList<String>()
        for ((uri, want) in items) {
            try {
                val now = timesOf(uri)
                if (want.fileMs > 0 && now.path != null && kotlin.math.abs(now.fileMs - want.fileMs) > 2000) {
                    if (java.io.File(now.path).setLastModified(want.fileMs)) rescan.add(now.path)
                }
            } catch (_: Exception) {
            }
        }
        if (rescan.isNotEmpty()) {
            val latch = CountDownLatch(rescan.size)
            MediaScannerConnection.scanFile(this, rescan.toTypedArray(), null) { _, _ -> latch.countDown() }
            latch.await(3L + rescan.size / 50, TimeUnit.SECONDS)
        }
        for ((uri, want) in items) {
            if (want.taken <= 0) continue
            try {
                if (timesOf(uri).taken != want.taken) {
                    val cv = ContentValues().apply { put(MediaStore.MediaColumns.DATE_TAKEN, want.taken) }
                    contentResolver.update(uri, cv, null, null)
                }
            } catch (_: Exception) {
            }
        }
    }

    /** 시험용: 모든 사진·동영상의 이름·폴더·시각. */
    private fun mediaDates(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val uri = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL)
        val sel = "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (?, ?)"
        val args = arrayOf(
            MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
            MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString()
        )
        contentResolver.query(
            uri,
            arrayOf(
                MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.MediaColumns.DATE_TAKEN, MediaStore.MediaColumns.DATE_ADDED, MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.DATA
            ),
            sel, args, null
        )?.use { c ->
            while (c.moveToNext()) {
                val path = c.getString(6)
                out.add(mapOf(
                    "id" to c.getLong(0), "name" to c.getString(1), "rel" to c.getString(2),
                    "taken" to (if (c.isNull(3)) 0L else c.getLong(3)), "added" to c.getLong(4), "modified" to c.getLong(5),
                    "fileMs" to (try { if (path != null) java.io.File(path).lastModified() else 0L } catch (_: Exception) { 0L })
                ))
            }
        }
        return out
    }

    private fun listFolder(relativePath: String): List<String> {
        val rel = if (relativePath.endsWith("/")) relativePath else "$relativePath/"
        val out = ArrayList<String>()
        val uri = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL)
        val sel = "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (?, ?)"
        val args = arrayOf(
            rel,
            MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
            MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString()
        )
        contentResolver.query(
            uri, arrayOf(MediaStore.Files.FileColumns._ID, MediaStore.Files.FileColumns.MEDIA_TYPE), sel, args, null
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                out.add(if (c.getInt(1) == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO) "v$id" else id.toString())
            }
        }
        return out
    }

    /** 경로만 바꿔 이동. 다른 앱 사진은 withConsent 로 허락받은 뒤에 불린다. */
    private fun moveAll(uris: List<Uri>, relativePath: String): Int {
        var moved = 0
        var firstError: Exception? = null
        val keep = ArrayList<Pair<Uri, Times>>()
        for (uri in uris) {
            // 옮기기 전 시각. 옮긴 뒤 바뀌었으면 되돌린다(갤러리 '최근 항목' 순서 유지).
            val before = timesOf(uri)
            val v = ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath) }
            // 한 장이 실패해도(지워졌거나 잠긴 파일) 나머지는 옮긴다. 하나도 못 옮겼을 때만 오류.
            try {
                val n = contentResolver.update(uri, v, null, null)
                moved += n
                if (n > 0) keep.add(uri to before)
            } catch (e: Exception) {
                // 새 폴더에 같은 이름 파일이 있으면 실패한다. 이름 뒤에 _1 을 붙여 한 번 더.
                val renamed = try {
                    val (name, _) = nameAndMime(uri)
                    val dot = name.lastIndexOf('.')
                    val alt = if (dot > 0) name.substring(0, dot) + "_1" + name.substring(dot) else name + "_1"
                    v.put(MediaStore.MediaColumns.DISPLAY_NAME, alt)
                    contentResolver.update(uri, v, null, null).also { if (it > 0) keep.add(uri to before) }
                } catch (e2: Exception) {
                    0
                }
                moved += renamed
                if (renamed == 0 && firstError == null) firstError = e
            }
        }
        keepTimes(keep)
        if (moved == 0 && firstError != null) throw firstError
        return moved
    }

    /** 사용자가 고른 폴더(SAF) 안에 하위 폴더를 만들고 복사. */
    private fun copyToTree(key: String, tree: Uri, segments: List<String>): Uri? {
        var dir = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (seg in segments) dir = findOrCreateDir(tree, dir, seg)
        val (name, mime) = nameAndMime(mediaUri(key))
        val target = DocumentsContract.createDocument(contentResolver, dir, mime, name) ?: return null
        copyStream(originalUri(key), target)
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

    /**
     * 허락받은 폴더(SAF) 중 [path] 폴더를 바꿀 수 있는 것. 부모(또는 그 위) 폴더를 허락받았으면 그것을 먼저 쓰고,
     * 맨 위 폴더처럼 부모를 고를 수 없으면 폴더 자신을 허락받은 것도 쓴다. (트리 URI, 저장소 이름 "primary" 등)
     */
    private fun treeFor(path: String): Pair<Uri, String>? {
        val parent = path.substringBeforeLast('/', "")
        var self: Pair<Uri, String>? = null
        for (p in contentResolver.persistedUriPermissions) {
            if (!p.isReadPermission || !p.isWritePermission) continue
            if (p.uri.authority != EXT_AUTH) continue
            val id = try { DocumentsContract.getTreeDocumentId(p.uri) } catch (e: Exception) { continue }
            val vol = id.substringBefore(':')
            val tp = id.substringAfter(':', "").trim('/')
            if (tp == path) { self = Pair(p.uri, vol); continue }
            if (tp.isEmpty() || parent == tp || parent.startsWith("$tp/")) return Pair(p.uri, vol)
        }
        return self
    }

    private fun docExists(uri: Uri): Boolean = try {
        contentResolver.query(uri, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null)
            ?.use { it.moveToFirst() } ?: false
    } catch (e: Exception) {
        false
    }

    private fun volumeRoot(vol: String): String =
        if (vol == "primary") Environment.getExternalStorageDirectory().absolutePath else "/storage/$vol"

    /**
     * 폴더 이름 바꾸기. 같은 이름 폴더가 이미 있으면 안의 파일을 그 폴더로 옮겨 합치고 빈 폴더를 지운다.
     * 끝나면 미디어 목록을 새로 읽게 해서 갤러리에 바로 보이게 한다.
     */
    private fun renameDir(path: String, newName: String): Map<String, Any> {
        val (tree, vol) = treeFor(path) ?: throw StorageFail("need_tree", path.substringBeforeLast('/', path))
        val parent = path.substringBeforeLast('/', "")
        val newPath = if (parent.isEmpty()) newName else "$parent/$newName"
        if (newPath == path) return mapOf("rel" to "$newPath/", "moved" to 0, "left" to 0)
        val src = DocumentsContract.buildDocumentUriUsingTree(tree, "$vol:$path")
        if (!docExists(src)) throw StorageFail("gone", path)
        val dst = DocumentsContract.buildDocumentUriUsingTree(tree, "$vol:$newPath")
        var moved = 0
        var left = 0
        var finalPath = newPath
        // 대소문자만 다른 이름은 같은 폴더로 보일 수 있어 합치지 않고 그대로 이름을 바꾼다.
        if (docExists(dst) && !newPath.equals(path, ignoreCase = true)) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) throw StorageFail("exists", newName)
            val parentDoc = DocumentsContract.buildDocumentUriUsingTree(tree, "$vol:$path")
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, "$vol:$path")
            val kids = ArrayList<String>()
            contentResolver.query(children, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null)
                ?.use { c -> while (c.moveToNext()) kids.add(c.getString(0)) }
            for (k in kids) {
                try {
                    DocumentsContract.moveDocument(
                        contentResolver, DocumentsContract.buildDocumentUriUsingTree(tree, k), parentDoc, dst
                    )
                    moved++
                } catch (e: Exception) {
                    left++
                }
            }
            if (left == 0) try { DocumentsContract.deleteDocument(contentResolver, src) } catch (e: Exception) { }
        } else {
            val out = DocumentsContract.renameDocument(contentResolver, src, newName)
                ?: throw StorageFail("rename_failed", "no result")
            finalPath = DocumentsContract.getDocumentId(out).substringAfter(':', newPath).trim('/')
        }
        // 미디어 목록 새로 읽기(예전 경로는 지워지고 새 경로가 들어간다). 최대 20초 기다린다.
        val root = volumeRoot(vol)
        val paths = arrayOf("$root/$path", "$root/$finalPath")
        val done = CountDownLatch(paths.size)
        MediaScannerConnection.scanFile(this, paths, null) { _, _ -> done.countDown() }
        done.await(20, TimeUnit.SECONDS)
        return mapOf("rel" to "$finalPath/", "moved" to moved, "left" to left)
    }
}
