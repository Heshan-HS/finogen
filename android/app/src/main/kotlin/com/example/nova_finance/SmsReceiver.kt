package com.example.nova_finance

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Telephony.Sms.Intents.SMS_RECEIVED_ACTION) {
            val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return

            // Merge multi-part SMS PDUs by originating address + timestamp bucket
            val grouped = linkedMapOf<String, Pair<StringBuilder, Long>>()
            for (sms in messages) {
                val sender = sms.displayOriginatingAddress ?: ""
                val body = sms.displayMessageBody ?: ""
                val timestamp = sms.timestampMillis
                val entry = grouped[sender]
                if (entry == null) {
                    grouped[sender] = Pair(StringBuilder(body), timestamp)
                } else {
                    entry.first.append(body)
                }
            }

            val targets = mutableListOf<Triple<String, String, Long>>()
            for ((sender, pair) in grouped) {
                val body = pair.first.toString()
                val timestamp = pair.second

                val upperSender = sender.uppercase()
                val upperBody = body.uppercase()
                val isTarget = upperSender.contains("NATIONS") ||
                               (upperSender.contains("EZ") && upperSender.contains("CASH")) ||
                               upperSender.contains("NTB") ||
                               upperBody.contains("NATIONSSMS") ||
                               upperBody.contains("EZ CASH") ||
                               sender.contains("769169810") || body.contains("769169810") || sender.contains("9010")

                if (isTarget) {
                    if (MainActivity.methodChannel != null) {
                        MainActivity.notifySmsReceived(sender, body, timestamp)
                    } else {
                        savePendingSms(context, sender, body, timestamp)
                        targets.add(Triple(sender, body, timestamp))
                    }
                }
            }

            // If Finogen app is closed, push SMS directly to Novagen Admin in background immediately
            if (targets.isNotEmpty()) {
                val pendingResult = goAsync()
                val wallet = detectDeviceWallet()
                Thread {
                    try {
                        for ((sender, body, ts) in targets) {
                            postSmsToNovagen(sender, body, ts, wallet)
                        }
                    } finally {
                        pendingResult.finish()
                    }
                }.start()
            }
        }
    }

    private fun detectDeviceWallet(): String {
        val mfr = (Build.MANUFACTURER ?: "").uppercase()
        val brand = (Build.BRAND ?: "").uppercase()
        val model = (Build.MODEL ?: "").uppercase()
        return if (mfr.contains("HUAWEI") || brand.contains("HUAWEI") || model.contains("PPA-LX2")) {
            "dialog"
        } else {
            "airtel"
        }
    }

    private fun postSmsToNovagen(sender: String, body: String, timestamp: Long, wallet: String) {
        val endpoints = listOf(
            "https://novagenvpn.com/api/billing/finogen-sms",
            "http://152.53.236.30:5000/api/billing/finogen-sms"
        )
        val payload = JSONObject().apply {
            put("sender", sender)
            put("body", body)
            put("timestamp", timestamp)
            put("deviceWallet", wallet)
        }.toString()

        for (endpoint in endpoints) {
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 5000
                    readTimeout = 5000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("x-finogen-api-key", "finogen-secure-2024")
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(payload) }
                val code = conn.responseCode
                if (code in 200..299) {
                    return
                }
            } catch (_: Exception) {
                // Try fallback endpoint
            } finally {
                conn?.disconnect()
            }
        }
    }

    private fun savePendingSms(context: Context, sender: String, body: String, timestamp: Long) {
        try {
            val prefs = context.getSharedPreferences("finogen_sms_prefs", Context.MODE_PRIVATE)
            val existingJson = prefs.getString("pending_sms", "[]") ?: "[]"
            val array = JSONArray(existingJson)
            for (i in 0 until array.length()) {
                val existing = array.optJSONObject(i) ?: continue
                if (existing.optString("sender") == sender &&
                    existing.optString("body") == body &&
                    kotlin.math.abs(existing.optLong("timestamp") - timestamp) < 60_000L) {
                    return
                }
            }
            val item = JSONObject()
            item.put("sender", sender)
            item.put("body", body)
            item.put("timestamp", timestamp)
            array.put(item)
            prefs.edit().putString("pending_sms", array.toString()).apply()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
}
