package com.kfueit.voicemate

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Native Android actions for VoiceMate (FR-03): list/launch apps, find contacts, place calls. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voicemate/native")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "listApps" -> {
                            val main = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                            val apps = packageManager.queryIntentActivities(main, 0).map {
                                mapOf(
                                    "label" to it.loadLabel(packageManager).toString(),
                                    "package" to it.activityInfo.packageName
                                )
                            }
                            result.success(apps)
                        }
                        "launchApp" -> {
                            val pkg = call.argument<String>("package")
                            val intent = pkg?.let { packageManager.getLaunchIntentForPackage(it) }
                            if (intent == null) {
                                result.success(false)
                            } else {
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                                result.success(true)
                            }
                        }
                        "findContact" -> {
                            val name = call.argument<String>("name") ?: ""
                            if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            val cursor = contentResolver.query(
                                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                                arrayOf(
                                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                                    ContactsContract.CommonDataKinds.Phone.NUMBER
                                ),
                                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} LIKE ?",
                                arrayOf("%$name%"),
                                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " ASC"
                            )
                            var found: Map<String, String>? = null
                            cursor?.use {
                                if (it.moveToFirst()) {
                                    found = mapOf(
                                        "name" to (it.getString(0) ?: ""),
                                        "number" to (it.getString(1) ?: "")
                                    )
                                }
                            }
                            result.success(found)
                        }
                        "startCall" -> {
                            val number = call.argument<String>("number") ?: ""
                            val uri = Uri.parse("tel:" + Uri.encode(number))
                            val granted = checkSelfPermission(Manifest.permission.CALL_PHONE) ==
                                PackageManager.PERMISSION_GRANTED
                            val intent = Intent(if (granted) Intent.ACTION_CALL else Intent.ACTION_DIAL, uri)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("NATIVE_ERROR", e.message, null)
                }
            }
    }
}
