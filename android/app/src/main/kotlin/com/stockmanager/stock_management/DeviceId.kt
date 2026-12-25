package com.stockmanager.stock_management

import android.annotation.SuppressLint
import android.content.Context
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Android's name for this app on this phone.
 *
 * Other apps get another one, and it needs no permission. It stays the same
 * when the app is removed and put on again. The other half is
 * lib/services/device_id.dart.
 */
class DeviceId(messenger: BinaryMessenger, context: Context) {
    init {
        MethodChannel(messenger, "smartshelfkart/device").setMethodCallHandler { call, result ->
            if (call.method == "id") result.success(read(context)) else result.notImplemented()
        }
    }

    @SuppressLint("HardwareIds")
    private fun read(context: Context): String? =
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
}
