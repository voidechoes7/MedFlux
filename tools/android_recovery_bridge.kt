package __PACKAGE__

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
__SECURE_ON_CREATE__
    private var pendingRecovery: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null
    private val recoveryRequest = 9148
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "qynx/recovery_file").setMethodCallHandler { call, result ->
            if (call.method != "save" && call.method != "open" && call.method != "saveAnki" && call.method != "saveCalendar") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (pendingRecovery != null) { result.error("BUSY", "Another file request is open.", null); return@setMethodCallHandler }
            try {
                val intent = if (call.method == "save" || call.method == "saveAnki" || call.method == "saveCalendar") {
                    val anki = call.method == "saveAnki"
                    val text = call.argument<String>("data") ?: error("No file data")
                    val filename = call.argument<String>("filename") ?: "QYNX-progress.qynxbackup"
                    require(filename.matches(Regex("[A-Za-z0-9_.-]{1,100}")))
                    val calendar = call.method == "saveCalendar"
                    if (calendar) require(filename == "MedFlux-plan.ics" && text.startsWith("BEGIN:VCALENDAR"))
                    if (anki) {
                        require(filename.matches(Regex("(qynx|medflux)-(step1|step2ck|step3)-flashcards\\.tsv")))
                        require(text.startsWith("#separator:tab\n#html:true\n#columns:Front\tBack\n"))
                    }
                    pendingBytes = text.toByteArray(Charsets.UTF_8)
                    require(pendingBytes!!.size <= 12 * 1024 * 1024)
                    Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = if (calendar) "text/calendar" else if (anki) "text/tab-separated-values" else "application/octet-stream"
                        putExtra(Intent.EXTRA_TITLE, filename)
                    }
                } else {
                    pendingBytes = null
                    Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "*/*" }
                }
                pendingRecovery = result
                startActivityForResult(intent, recoveryRequest)
            } catch (_: Exception) { pendingBytes = null; pendingRecovery = null; result.error("FILE_ERROR", "Could not open the system file picker.", null) }
        }
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != recoveryRequest) return
        val callback = pendingRecovery ?: return
        val bytes = pendingBytes
        pendingRecovery = null; pendingBytes = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) { callback.success(null); return }
        try {
            val uri = data.data!!
            if (bytes != null) {
                contentResolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }
                callback.success(true)
            } else {
                val max = 12 * 1024 * 1024
                val text = contentResolver.openInputStream(uri)!!.use { input ->
                    val output = java.io.ByteArrayOutputStream()
                    val buffer = ByteArray(8192); var total = 0
                    while (true) {
                        val count = input.read(buffer); if (count < 0) break
                        total += count; require(total <= max); output.write(buffer, 0, count)
                    }
                    output.toString("UTF-8")
                }
                callback.success(text)
            }
        } catch (_: Exception) { callback.error("FILE_ERROR", "Could not read or save the file.", null) }
    }
}
