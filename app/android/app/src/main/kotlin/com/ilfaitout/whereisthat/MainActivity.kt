package com.ilfaitout.whereisthat

import android.content.Context
import android.net.ConnectivityManager
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Answers for photo backup: see specs/005-photo-sync/research.md,
        // "Wi-Fi only and free space".
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.ilfaitout.whereisthat/device",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isUnmetered" -> {
                    val connectivity =
                        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                    // No network at all counts as metered: nothing is sent.
                    val connected = connectivity.activeNetwork != null
                    result.success(connected && !connectivity.isActiveNetworkMetered)
                }
                "freeBytes" -> result.success(StatFs(filesDir.path).availableBytes)
                else -> result.notImplemented()
            }
        }
    }
}
