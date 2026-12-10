package com.hagulu.nook.bbbook.widget

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque

/**
 * 앱(Flutter)과 홈 화면 위젯을 잇는 채널(`lib/features/home_widget/data/home_widget_platform.dart`).
 *
 * - `saveSnapshot`: 앱이 만든 위젯 내용을 저장하고 놓인 위젯을 모두 다시 그린다.
 * - `getSharedDirectory`: 표지 썸네일을 둘 폴더.
 * - `takeLaunch`: 위젯을 눌러 앱이 열린 진입 주소를 하나씩 꺼낸다.
 *
 * 위젯 진입 Intent는 데이터 URI 없이 전용 action + extra로 받는다 — Flutter 기본 딥링크
 * 처리(Intent data → 라우트)나 기존 파일 공유 처리(ACTION_VIEW)와 섞이지 않게 하기 위함이다.
 */
object HomeWidgetBridge {
    const val ACTION_WIDGET_LAUNCH = "com.hagulu.nook.bbbook.action.WIDGET_LAUNCH"
    const val EXTRA_URI = "com.hagulu.nook.bbbook.extra.WIDGET_URI"
    private const val CHANNEL = "com.hagulu.nook.bbbook/home_widget"

    private val pendingLaunches = ArrayDeque<String>()
    private var channel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(context: Context, messenger: BinaryMessenger) {
        val appContext = context.applicationContext
        channel = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSharedDirectory" ->
                        result.success(HomeWidgetStore.sharedDirectory(appContext).absolutePath)
                    "saveSnapshot" -> {
                        val json = call.argument<String>("snapshot")
                        if (json == null) {
                            result.error("INVALID_SNAPSHOT", "snapshot is required", null)
                            return@setMethodCallHandler
                        }
                        // 표지 디코딩이 있어 메인 스레드 밖에서, 화살표 전환과 같은 큐에서 그린다.
                        HomeWidgetRenderer.executor.execute {
                            try {
                                HomeWidgetStore.saveSnapshot(appContext, json)
                                HomeWidgetRenderer.updateAll(appContext)
                                mainHandler.post { result.success(null) }
                            } catch (_: Exception) {
                                Log.w("BBBookHomeWidget", "Widget update failed")
                                mainHandler.post {
                                    result.error("UPDATE_FAILED", "Widget update failed", null)
                                }
                            }
                        }
                    }
                    "takeLaunch" -> result.success(synchronized(pendingLaunches) { pendingLaunches.pollFirst() })
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /**
     * 위젯 진입 Intent면 주소를 보관하고 Intent에서 지운다(구성 변경으로 다시 처리되지
     * 않게). 최근 앱 목록에서 다시 연 경우는 예전 진입을 반복하지 않는다.
     */
    fun captureLaunch(intent: Intent?): Boolean {
        if (intent?.action != ACTION_WIDGET_LAUNCH) return false
        val uri = intent.getStringExtra(EXTRA_URI)
        intent.removeExtra(EXTRA_URI)
        intent.action = Intent.ACTION_MAIN
        val fromHistory = (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (uri == null || fromHistory) return true
        synchronized(pendingLaunches) {
            pendingLaunches.clear()
            pendingLaunches.addLast(uri)
        }
        channel?.invokeMethod("launchAvailable", null)
        return true
    }
}
