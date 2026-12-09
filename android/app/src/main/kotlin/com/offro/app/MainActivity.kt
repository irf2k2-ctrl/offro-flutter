package com.offro.app

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import java.io.File
import android.telephony.TelephonyManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Phase E: country hint for the phone-number screens. TelephonyManager.getSimCountryIso() and
        // getNetworkCountryIso() need NO permission (no READ_PHONE_STATE). Only the two-letter country codes are
        // returned; no number, no SIM serial, nothing else. Any failure returns nulls and the app falls back to
        // the device locale, then India.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.offro.app/device_country")
            .setMethodCallHandler { call, result ->
                if (call.method == "getCountryIsos") {
                    val out = HashMap<String, String?>()
                    try {
                        val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                        out["sim"] = tm?.simCountryIso?.takeIf { it.isNotBlank() }
                        out["network"] = tm?.networkCountryIso?.takeIf { it.isNotBlank() }
                    } catch (e: Exception) {
                        out["sim"] = null
                        out["network"] = null
                    }
                    result.success(out)
                } else {
                    result.notImplemented()
                }
            }

        // Share & Earn: send the referral image + caption straight to WhatsApp (or WhatsApp Business). Returns false when neither is
        // installed or anything fails; Dart then falls back to the normal share sheet.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.offro.app/whatsapp_share")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") {
                    result.notImplemented()
                } else {
                    var ok = false
                    try {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mime") ?: "image/png"
                        val text = call.argument<String>("text") ?: ""
                        val uri = if (path.isNullOrEmpty()) null
                            else FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
                        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
                            try {
                                val intent = Intent(Intent.ACTION_SEND)
                                intent.setPackage(pkg)
                                intent.type = if (uri != null) mime else "text/plain"
                                intent.putExtra(Intent.EXTRA_TEXT, text)
                                if (uri != null) {
                                    intent.putExtra(Intent.EXTRA_STREAM, uri)
                                    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(intent)
                                ok = true
                                break
                            } catch (e: Exception) {
                                // this WhatsApp variant is not installed; try the next one
                            }
                        }
                    } catch (e: Exception) {
                        ok = false
                    }
                    result.success(ok)
                }
            }
    }
}
