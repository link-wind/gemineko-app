package com.gemineko.gemineko_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.gemineko/app_updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSupportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                    "installApk" -> try {
                        result.success(installApk(requireNotNull(call.argument<String>("path"))))
                    } catch (_: IllegalArgumentException) {
                        result.error("invalid_path", "安装包路径无效，请重新下载", null)
                    } catch (_: Exception) {
                        result.error("install_failed", "无法打开安装器，请检查安装权限后重试", null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun installApk(path: String): String {
        val root = File(cacheDir.canonicalFile, "updates")
        val apk = File(path).canonicalFile
        require(root == root.canonicalFile && apk.path.startsWith(root.path + File.separator))
        require(apk.isFile && apk.name.endsWith(".apk"))

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            return "permissionRequired"
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
        startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        })
        return "opened"
    }
}
