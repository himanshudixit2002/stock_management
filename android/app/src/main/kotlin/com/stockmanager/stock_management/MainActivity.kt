package com.stockmanager.stock_management

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Explicit SystemBarStyle args so Kotlin emits
        // `invoke-static EdgeToEdge.enable(ComponentActivity, SystemBarStyle, SystemBarStyle)`
        // instead of the synthetic `enable$default` wrapper. Play Console's
        // static analyzer matches the former, not the latter.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ShopMedia(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        DeviceId(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        voiceFocus = VoiceFocus(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        phoneBook = PhoneBook(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    /** The app may close while Nova speaks. */
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voiceFocus?.letGo()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var voiceFocus: VoiceFocus? = null
    private var phoneBook: PhoneBook? = null

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (phoneBook?.onResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }
}
