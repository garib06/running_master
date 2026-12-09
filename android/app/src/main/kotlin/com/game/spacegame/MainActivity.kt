package com.game.spacegame

import com.secmtp.flutter.interstitial.ATAdInterstitialManger
import com.secmtp.flutter.reward.ATAdRewardVideoManger
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var topOnCommands: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        topOnCommands = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "run_and_raid/topon",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                var replied = false
                // The 1.0.18 managers dispatch these commands without replying.
                // Acknowledging dispatch does not mean the ad loaded or played.
                val reply = object : MethodChannel.Result {
                    override fun success(value: Any?) {
                        if (replied) return
                        replied = true
                        result.success(value)
                    }

                    override fun error(code: String, message: String?, details: Any?) {
                        if (replied) return
                        replied = true
                        result.error(code, message, details)
                    }

                    override fun notImplemented() {
                        if (replied) return
                        replied = true
                        result.notImplemented()
                    }
                }
                try {
                    val dispatched = when (call.method) {
                        "loadInterstitialAd", "showInterstitialAd" ->
                            ATAdInterstitialManger.getInstance().handleMethodCall(call, reply)
                        "loadRewardedVideo", "showRewardedVideo" ->
                            ATAdRewardVideoManger.getInstance().handleMethodCall(call, reply)
                        else -> false
                    }
                    if (dispatched) reply.success(null) else reply.notImplemented()
                } catch (error: Exception) {
                    reply.error("TOPON_DISPATCH_FAILED", error.javaClass.simpleName, null)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        topOnCommands?.setMethodCallHandler(null)
        topOnCommands = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
