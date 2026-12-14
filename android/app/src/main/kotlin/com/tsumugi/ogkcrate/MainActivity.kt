package com.tsumugi.ogkcrate

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.view.RoundedCorner
import android.view.WindowInsets
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 暴露系统屏幕圆角半径给 Dart 侧。
 *
 * Flutter 没有读取屏幕圆角的 API（`MediaQuery` 只给安全区与刘海，圆角不在其中），
 * 所以只能在原生侧用 Android 11（API 30）起才有的 `RoundedCorner` 自己读，再通过
 * MethodChannel 传回。
 *
 * 返回值是**物理像素**，由 Dart 侧除以 `devicePixelRatio` 换成 dp。
 * 读不到（系统版本太低 / 设备没有圆角 / 厂商没有上报）时返回 0，
 * Dart 侧据此回落到 51dp。
 *
 * 四个角通常一样，但横屏时上下可能不同，所以取「四角里最小的那个」——按钮要贴的
 * 是**屏幕边缘**，最小半径才是不会顶出圆角的那个值。
 */
class MainActivity : FlutterActivity() {
    private var pendingAvatar: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "screenCornerRadius" -> result.success(readCornerRadiusPx())
                    "pickPlayerAvatar" -> {
                        if (pendingAvatar != null) {
                            result.error("busy", "已有图片选择操作", null)
                        } else {
                            pendingAvatar = result
                            try {
                                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "image/*"
                                }, PICK_AVATAR_REQUEST)
                            } catch (_: Exception) {
                                pendingAvatar = null
                                result.error("pick_failed", "无法打开图片选择器", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_AVATAR_REQUEST) {
            val result = pendingAvatar ?: return
            if (resultCode != Activity.RESULT_OK) {
                pendingAvatar = null
                result.success(null)
                return
            }
            val uri = data?.data
            Thread {
                try {
                    if (uri == null || uri.scheme != "content") throw java.io.IOException()
                    val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                        // 限制输入体积，不申请整个相册权限，也不保留临时 URI。
                        val out = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            total += count
                            if (total > 20 * 1024 * 1024) throw java.io.IOException("图片超过 20 MB")
                            out.write(buffer, 0, count)
                        }
                        out.toByteArray()
                    } ?: throw java.io.IOException()
                    runOnUiThread {
                        if (pendingAvatar === result) {
                            pendingAvatar = null
                            result.success(bytes)
                        }
                    }
                } catch (_: Exception) {
                    runOnUiThread {
                        if (pendingAvatar === result) {
                            pendingAvatar = null
                            result.error("pick_failed", "无法读取图片（最大 20 MB）", null)
                        }
                    }
                }
            }.start()
            return
        }
    }

    private fun readCornerRadiusPx(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return 0
        val decor = window?.decorView ?: return 0
        val insets: WindowInsets = decor.rootWindowInsets ?: return 0

        val corners = intArrayOf(
            RoundedCorner.POSITION_TOP_LEFT,
            RoundedCorner.POSITION_TOP_RIGHT,
            RoundedCorner.POSITION_BOTTOM_LEFT,
            RoundedCorner.POSITION_BOTTOM_RIGHT,
        )
        var smallest = 0
        for (position in corners) {
            val radius = insets.getRoundedCorner(position)?.radius ?: continue
            if (radius <= 0) continue
            smallest = if (smallest == 0) radius else minOf(smallest, radius)
        }
        return smallest
    }

    private companion object {
        const val SAVE_JSON_REQUEST = 4209
        const val PICK_AVATAR_REQUEST = 4210
        const val CHANNEL = "com.tsumugi.ogkcrate/display"
    }
}
