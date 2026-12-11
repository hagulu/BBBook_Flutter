package com.hagulu.nook.bbbook.widget

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import com.hagulu.nook.bbbook.MainActivity

/**
 * 홈 화면에서 위젯을 길게 눌러 고른 "설정"(Android 12 이상, 위젯 정보의 `configure`).
 * 화면 없이 앱의 홈 화면 위젯 설정(배경 불투명도)으로 보내고 바로 닫는다.
 * 위젯을 놓을 때는 열리지 않는다(`configuration_optional`).
 */
class WidgetConfigureActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        setResult(
            RESULT_OK,
            Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId),
        )
        startActivity(
            Intent(this, MainActivity::class.java).apply {
                action = HomeWidgetBridge.ACTION_WIDGET_LAUNCH
                putExtra(HomeWidgetBridge.EXTRA_URI, "bbbookwidget://open/?action=settings")
                // 앱이 이미 떠 있으면 그 화면 위의 다른 화면을 닫고 기존 앱 화면으로 돌아간다
                // (위젯을 누를 때마다 앱 화면이 하나씩 더 쌓이지 않게).
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
        )
        finish()
    }
}
