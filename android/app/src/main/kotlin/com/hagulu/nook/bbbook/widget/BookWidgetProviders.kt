package com.hagulu.nook.bbbook.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log

/**
 * 위젯 공통 동작: 그리기, 크기 변경 시 다시 그리기, 좌우 화살표로 책 전환(앱 실행 없음),
 * 위젯 삭제 시 선택 상태 정리.
 */
abstract class BookWidgetProvider(private val kind: WidgetKind) : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        runInOrder {
            for (id in appWidgetIds) HomeWidgetRenderer.update(context, appWidgetManager, id, kind)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        runInOrder { HomeWidgetRenderer.update(context, appWidgetManager, appWidgetId, kind) }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        runInOrder { HomeWidgetStore.clearSelection(context, appWidgetIds) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val step = when (intent.action) {
            HomeWidgetRenderer.ACTION_PREVIOUS -> -1
            HomeWidgetRenderer.ACTION_NEXT -> 1
            else -> {
                super.onReceive(context, intent)
                return
            }
        }
        val appWidgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        val manager = AppWidgetManager.getInstance(context)
        // 이 제공자에 실제로 놓인 위젯에 대한 요청만 받는다(시스템 위젯 갱신을 받으려면
        // 리시버가 외부에 공개돼 있어야 해서, 임의의 전환 요청을 여기서 걸러 낸다).
        val ownIds = manager.getAppWidgetIds(ComponentName(context, javaClass))
        if (appWidgetId !in ownIds) return
        runInOrder {
            HomeWidgetStore.move(context, appWidgetId, step)
            HomeWidgetRenderer.update(context, manager, appWidgetId, kind)
        }
    }

    /** 위젯 갱신 큐에서 차례로 실행하고, 끝날 때까지 브로드캐스트를 살려 둔다. */
    private fun runInOrder(block: () -> Unit) {
        val pending = goAsync()
        HomeWidgetRenderer.executor.execute {
            try {
                block()
            } catch (_: Exception) {
                Log.w("BBBookHomeWidget", "Widget update failed")
            } finally {
                pending.finish()
            }
        }
    }
}

/** 정보 표시형 위젯 "지금 읽는 책". */
class ReadingBookWidgetProvider : BookWidgetProvider(WidgetKind.READING)

/** 빠른 기록형 위젯 "빠른 독서 기록". */
class QuickRecordWidgetProvider : BookWidgetProvider(WidgetKind.QUICK)

/** 표지 없는 한 줄 빠른 기록형 위젯 "빠른 독서 기록(한 줄)". */
class MiniRecordWidgetProvider : BookWidgetProvider(WidgetKind.MINI)
