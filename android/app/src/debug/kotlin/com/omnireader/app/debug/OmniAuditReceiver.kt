package com.omnireader.app.debug

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.omnireader.feature.ui.reader.OmniAuditBridge
import com.omnireader.feature.ui.reader.ParsedAuditCommand
import com.omnireader.feature.ui.reader.parseAuditCommand
import java.io.File

/**
 * Debug-only explicit broadcast receiver (`src/debug/`).
 * Completely absent from Release APKs. Zero network permissions, zero hot-path logging.
 */
class OmniAuditReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        OmniAuditBridge.enabled = true
        val appCtx = context.applicationContext
        OmniAuditBridge.onAuditJsonFileWrite = { fileName, json ->
            runCatching {
                val dir = appCtx.getExternalFilesDir("audit") ?: File(appCtx.filesDir, "audit")
                if (!dir.exists()) dir.mkdirs()
                File(dir, fileName).writeText(json, Charsets.UTF_8)
            }
        }

        val extras = intent.extras
        val params = HashMap<String, String>()
        if (extras != null) {
            for (key in extras.keySet()) {
                val value = extras.get(key)
                if (value != null) {
                    params[key] = value.toString()
                }
            }
        }
        val parsed = parseAuditCommand(params["cmd"], params, OmniAuditBridge.nextSeq())
        when (parsed) {
            is ParsedAuditCommand.Jump -> {
                OmniAuditBridge.emitJump(parsed.request)
            }
            is ParsedAuditCommand.Scrub -> {
                OmniAuditBridge.emitScrub(parsed.state)
            }
            is ParsedAuditCommand.DragPath -> {
                OmniAuditBridge.emitDragPath(parsed.request)
            }
            ParsedAuditCommand.TelemetryReset -> {
                OmniAuditBridge.resetTelemetry()
            }
            ParsedAuditCommand.TelemetryDump -> {
                val json = OmniAuditBridge.dumpTelemetry()
                Log.i(TAG_JSON, json)
            }
            is ParsedAuditCommand.Invalid -> {
                Log.w(TAG_JSON, "{\"error\":\"${parsed.reason}\"}")
            }
        }
    }

    companion object {
        private const val TAG_JSON = "OMNI_AUDIT_JSON"
    }
}
