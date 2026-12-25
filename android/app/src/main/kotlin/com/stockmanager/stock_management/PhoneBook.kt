package com.stockmanager.stock_management

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Lets somebody choose one number from the contacts of the phone.
 *
 * Android hands over the one that was chosen and nothing else, so the app asks for
 * no permission to read contacts. The other end is `phone_book_device.dart`.
 */
class PhoneBook(messenger: BinaryMessenger, private val activity: Activity) {
    private var waiting: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "smartshelf/phone_book").setMethodCallHandler { call, result ->
            if (call.method == "pick") pick(result) else result.notImplemented()
        }
    }

    private fun pick(result: MethodChannel.Result) {
        // Pressed twice: the first one never comes back.
        waiting?.success(null)
        waiting = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(
                Intent(Intent.ACTION_PICK, Phone.CONTENT_URI),
                REQUEST,
            )
        } catch (e: ActivityNotFoundException) {
            waiting = null
            result.error("none", "No contacts app", null)
        }
    }

    /** True when [requestCode] was ours. */
    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = waiting ?: return true
        waiting = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            val person = activity.contentResolver
                .query(uri, arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER), null, null, null)
                ?.use { row ->
                    if (!row.moveToFirst()) {
                        null
                    } else {
                        mapOf(
                            "name" to (row.getString(0) ?: ""),
                            "phone" to (row.getString(1) ?: ""),
                        )
                    }
                }
            result.success(person)
        } catch (e: Exception) {
            result.error("unreadable", e.message, null)
        }
        return true
    }

    private companion object {
        const val REQUEST = 4207
    }
}
