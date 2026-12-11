package com.hagulu.nook.bbbook.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Typeface
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.BitmapShader
import android.os.Build
import android.net.Uri
import android.os.Bundle
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.style.StyleSpan
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.util.SizeF
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import android.view.View
import android.widget.RemoteViews
import com.hagulu.nook.bbbook.MainActivity
import com.hagulu.nook.bbbook.R

/** 위젯 종류. 각자 다른 크기별 레이아웃을 갖는다. */
enum class WidgetKind { READING, QUICK, MINI }

/**
 * 크기별 레이아웃. [minWidthDp]·[minHeightDp]는 이 레이아웃이 들어가는 최소 크기다 —
 * Android 12 이상은 시스템이 들어맞는 것 중 가장 큰 레이아웃을 고르고, 그 아래는
 * [pick]이 같은 규칙으로 고른다.
 */
/** 기기 설정을 따르는 레이아웃과 라이트·다크 고정 사본(scripts/generate_widget_theme_variants.py). */
internal class Themed(val system: Int, val light: Int, val dark: Int) {
    fun of(theme: String) = when (theme) {
        WidgetSnapshot.THEME_LIGHT -> light
        WidgetSnapshot.THEME_DARK -> dark
        else -> system
    }
}

internal enum class WidgetLayout(
    val kind: WidgetKind,
    val layouts: Themed,
    val minWidthDp: Float,
    val minHeightDp: Float,
) {
    // 지금 읽는 책: 한 줄(4×1 기본), 정사각형(2×2), 가로형(4×2).
    READING_ROW(WidgetKind.READING, Themed(R.layout.widget_reading_row, R.layout.widget_reading_row_light, R.layout.widget_reading_row_dark), 110f, 40f),
    READING_SQUARE(WidgetKind.READING, Themed(R.layout.widget_reading_square, R.layout.widget_reading_square_light, R.layout.widget_reading_square_dark), 100f, 100f),
    READING_WIDE(WidgetKind.READING, Themed(R.layout.widget_reading_wide, R.layout.widget_reading_wide_light, R.layout.widget_reading_wide_dark), 200f, 100f),

    // 빠른 독서 기록: 책 정보 행 + 아래 기능 버튼 한 행 하나뿐(높이 2칸 고정).
    QUICK_BOTTOM(WidgetKind.QUICK, Themed(R.layout.widget_quick_bottom, R.layout.widget_quick_bottom_light, R.layout.widget_quick_bottom_dark), 110f, 100f),

    // 빠른 독서 기록(한 줄): 표지 없이 위 제목·전환, 아래 기능 버튼(높이 1칸 고정).
    MINI_ROW(WidgetKind.MINI, Themed(R.layout.widget_mini_row, R.layout.widget_mini_row_light, R.layout.widget_mini_row_dark), 250f, 40f),
    ;

    val area get() = minWidthDp * minHeightDp
    val hasActions get() = kind != WidgetKind.READING

    companion object {
        fun of(kind: WidgetKind) = entries.filter { it.kind == kind }

        fun pick(kind: WidgetKind, widthDp: Float, heightDp: Float): WidgetLayout {
            val candidates = of(kind)
            return candidates
                .filter { widthDp >= it.minWidthDp && heightDp >= it.minHeightDp }
                .maxByOrNull { it.area }
                ?: candidates.minBy { it.area }
        }
    }
}

object HomeWidgetRenderer {
    const val ACTION_PREVIOUS = "com.hagulu.nook.bbbook.widget.PREVIOUS"
    const val ACTION_NEXT = "com.hagulu.nook.bbbook.widget.NEXT"

    private const val COVER_WIDTH_PX = 120
    private val MESSAGE_LAYOUT = Themed(
        R.layout.widget_message,
        R.layout.widget_message_light,
        R.layout.widget_message_dark,
    )
    private const val COVER_HEIGHT_PX = 180

    /**
     * 모든 위젯 그리기와 책 선택 변경을 이 한 줄 큐에서 차례로 처리한다. 앱의 새 스냅샷
     * 반영과 화살표 전환이 따로 돌면 먼저 시작한 그리기가 나중에 끝나 방금 고른 책을
     * 이전 책으로 덮을 수 있다.
     */
    val executor: ExecutorService = Executors.newSingleThreadExecutor()

    /** 놓여 있는 모든 위젯을 다시 그린다(앱이 새 스냅샷을 발행했을 때). */
    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (kind in WidgetKind.entries) {
            val ids = manager.getAppWidgetIds(ComponentName(context, providerClass(kind)))
            for (id in ids) update(context, manager, id, kind)
        }
    }

    fun update(context: Context, manager: AppWidgetManager, appWidgetId: Int, kind: WidgetKind) {
        val snapshot = HomeWidgetStore.readSnapshot(context)
        val views = if (!snapshot.isReady) {
            messageViews(context, appWidgetId, kind, snapshot)
        } else {
            val index = HomeWidgetStore.resolveIndex(context, appWidgetId, snapshot)
            val book = snapshot.books[index]
            // 한 줄(표지 없음) 위젯은 표지를 읽지 않는다.
            val cover = if (kind == WidgetKind.MINI) null else loadCover(context, book.coverFileName)
            val position = Position(index + 1, snapshot.books.size)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                RemoteViews(
                    WidgetLayout.of(kind).associate { layout ->
                        SizeF(layout.minWidthDp, layout.minHeightDp) to
                            bookViews(context, appWidgetId, layout, book, position, cover, snapshot.opacity, snapshot.theme)
                    },
                )
            } else {
                val options = manager.getAppWidgetOptions(appWidgetId)
                // 세로 화면 기준: 폭은 최소 폭, 높이는 최대 높이.
                val width = options.dimension(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                val height = options.dimension(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                val layout = if (width <= 0f || height <= 0f) {
                    WidgetLayout.of(kind).first()
                } else {
                    WidgetLayout.pick(kind, width, height)
                }
                bookViews(context, appWidgetId, layout, book, position, cover, snapshot.opacity, snapshot.theme)
            }
        }
        manager.updateAppWidget(appWidgetId, views)
    }

    private data class Position(val current: Int, val total: Int)

    /** "120 / 300쪽"·"120쪽"에서 현재 쪽 숫자를 굵게 한다. */
    private fun pageText(label: String?): CharSequence {
        if (label.isNullOrEmpty()) return ""
        val current = Regex("^[0-9][0-9,]*").find(label) ?: return label
        return SpannableString(label).apply {
            setSpan(
                StyleSpan(Typeface.BOLD),
                0,
                current.range.last + 1,
                Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
            )
        }
    }

    /** 위젯 바탕 레이어에 앱 설정의 불투명도를 입힌다(글자·버튼은 그대로). */
    private fun applyOpacity(views: RemoteViews, opacity: Int) {
        views.setInt(R.id.widget_bg, "setImageAlpha", opacity * 255 / 100)
    }

    private fun bookViews(
        context: Context,
        appWidgetId: Int,
        layout: WidgetLayout,
        book: WidgetBook,
        position: Position,
        cover: Bitmap?,
        opacity: Int,
        theme: String,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, layout.layouts.of(theme))
        applyOpacity(views, opacity)

        // 책 전환: 한 권뿐이면 화살표와 순번을 숨긴다.
        val switchable = position.total > 1
        val switchVisibility = if (switchable) View.VISIBLE else View.GONE
        views.setViewVisibility(R.id.widget_prev, switchVisibility)
        views.setViewVisibility(R.id.widget_next, switchVisibility)
        views.setViewVisibility(R.id.widget_index, switchVisibility)
        if (switchable) {
            views.setTextViewText(R.id.widget_index, "${position.current}/${position.total}")
            views.setOnClickPendingIntent(
                R.id.widget_prev,
                switchIntent(context, appWidgetId, layout.kind, ACTION_PREVIOUS),
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                switchIntent(context, appWidgetId, layout.kind, ACTION_NEXT),
            )
        }

        // 표지: 앱 썸네일과 같은 2:3. 없으면 앱 기본 표지처럼 옅은 면 위에 제목을 둔다.
        if (layout.kind == WidgetKind.MINI) {
            // 표지 자리가 없다.
        } else if (cover != null) {
            views.setImageViewBitmap(R.id.widget_cover_image, cover)
            views.setViewVisibility(R.id.widget_cover_image, View.VISIBLE)
            views.setViewVisibility(R.id.widget_cover_placeholder, View.GONE)
        } else {
            views.setImageViewBitmap(R.id.widget_cover_placeholder, placeholderTitle(book.title))
            views.setViewVisibility(R.id.widget_cover_image, View.GONE)
            views.setViewVisibility(R.id.widget_cover_placeholder, View.VISIBLE)
        }

        views.setTextViewText(R.id.widget_title, book.title)
        views.setTextViewText(R.id.widget_author, book.author ?: "")
        views.setViewVisibility(
            R.id.widget_author,
            if (book.author.isNullOrEmpty()) View.GONE else View.VISIBLE,
        )
        views.setTextViewText(R.id.widget_page, pageText(book.pageLabel))
        views.setViewVisibility(
            R.id.widget_page,
            if (book.pageLabel.isNullOrEmpty()) View.INVISIBLE else View.VISIBLE,
        )

        // 전체 쪽수를 모르면 진행률과 바를 숨긴다.
        val percent = book.percent
        if (percent != null) {
            views.setTextViewText(R.id.widget_percent, "$percent%")
            views.setViewVisibility(R.id.widget_percent, View.VISIBLE)
            views.setViewVisibility(R.id.widget_progress, View.VISIBLE)
            views.setProgressBar(R.id.widget_progress, 100, percent, false)
        } else {
            views.setViewVisibility(R.id.widget_percent, View.GONE)
            views.setViewVisibility(R.id.widget_progress, View.GONE)
        }

        // 화살표를 뺀 나머지 영역: 이 책의 기록 상세.
        val detail = launchIntent(context, appWidgetId, layout.kind, LaunchTarget.DETAIL, book)
        views.setOnClickPendingIntent(android.R.id.background, detail)
        if (layout.hasActions) {
            views.setOnClickPendingIntent(R.id.widget_info_area, detail)
            // 앱에 쪽수 입력칸이 없는 책(전체 쪽수를 모름)은 버튼을 숨긴다.
            views.setViewVisibility(
                R.id.widget_action_page,
                if (book.canRecordPage) View.VISIBLE else View.GONE,
            )
            views.setOnClickPendingIntent(
                R.id.widget_action_page,
                launchIntent(context, appWidgetId, layout.kind, LaunchTarget.PAGE, book),
            )
            views.setOnClickPendingIntent(
                R.id.widget_action_memo,
                launchIntent(context, appWidgetId, layout.kind, LaunchTarget.MEMO, book),
            )
            views.setOnClickPendingIntent(
                R.id.widget_action_finish,
                launchIntent(context, appWidgetId, layout.kind, LaunchTarget.FINISH, book),
            )
        }
        return views
    }

    /** 책이 없거나(빈 상태) 로그인 전이면 한 줄 안내와 이동만 둔다. */
    private fun messageViews(
        context: Context,
        appWidgetId: Int,
        kind: WidgetKind,
        snapshot: WidgetSnapshot,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, MESSAGE_LAYOUT.of(snapshot.theme))
        applyOpacity(views, snapshot.opacity)
        if (snapshot.isSignedOut) {
            views.setTextViewText(R.id.widget_message_title, context.getString(R.string.widget_signed_out_title))
            views.setTextViewText(R.id.widget_message_action, context.getString(R.string.widget_signed_out_action))
            views.setOnClickPendingIntent(
                android.R.id.background,
                launchIntent(context, appWidgetId, kind, LaunchTarget.APP, null),
            )
        } else {
            views.setTextViewText(R.id.widget_message_title, context.getString(R.string.widget_empty_title))
            views.setTextViewText(R.id.widget_message_action, context.getString(R.string.widget_empty_action))
            views.setOnClickPendingIntent(
                android.R.id.background,
                launchIntent(context, appWidgetId, kind, LaunchTarget.LIBRARY, null),
            )
        }
        return views
    }

    private enum class LaunchTarget(val action: String, val code: Int) {
        DETAIL("detail", 1),
        PAGE("page", 2),
        MEMO("memo", 3),
        FINISH("finish", 4),
        LIBRARY("library", 5),
        APP("app", 6),
    }

    private fun launchIntent(
        context: Context,
        appWidgetId: Int,
        kind: WidgetKind,
        target: LaunchTarget,
        book: WidgetBook?,
    ): PendingIntent {
        val uri = buildString {
            append("bbbookwidget://open/?action=").append(target.action)
            if (book != null) {
                append("&book=").append(book.id)
                append("&owner=").append(Uri.encode(book.owner))
            }
            append("&widget=").append(kind.name.lowercase())
        }
        val intent = Intent(context, MainActivity::class.java).apply {
            action = HomeWidgetBridge.ACTION_WIDGET_LAUNCH
            putExtra(HomeWidgetBridge.EXTRA_URI, uri)
            // 책·소유자가 다른 진입은 다른 PendingIntent로 둔다. 같은 식별이면
            // FLAG_UPDATE_CURRENT가 아직 런처에 남은 이전 화면 버튼의 책까지 바꿔,
            // A 책을 보며 누른 버튼이 B 책을 열 수 있다.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) identifier = uri
            // 앱이 이미 떠 있으면 그 화면 위의 다른 화면을 닫고 기존 앱 화면으로 돌아간다
            // (위젯을 누를 때마다 앱 화면이 하나씩 더 쌓이지 않게).
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode(appWidgetId, target.code),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun switchIntent(context: Context, appWidgetId: Int, kind: WidgetKind, action: String): PendingIntent {
        val intent = Intent(context, providerClass(kind)).apply {
            this.action = action
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode(appWidgetId, if (action == ACTION_PREVIOUS) 7 else 8),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** 위젯·동작마다 다른 요청 코드(같으면 PendingIntent가 서로 덮어쓴다). */
    private fun requestCode(appWidgetId: Int, code: Int) = appWidgetId * 16 + code

    private fun providerClass(kind: WidgetKind) = when (kind) {
        WidgetKind.READING -> ReadingBookWidgetProvider::class.java
        WidgetKind.QUICK -> QuickRecordWidgetProvider::class.java
        WidgetKind.MINI -> MiniRecordWidgetProvider::class.java
    }

    private fun Bundle.dimension(key: String): Float = getInt(key, 0).toFloat()

    /** 표지 썸네일을 읽어 모서리를 둥글게 만든다. 없거나 못 읽으면 null(기본 표지). */
    private fun loadCover(context: Context, fileName: String?): Bitmap? {
        val file = fileName?.let { HomeWidgetStore.coverFile(context, it) } ?: return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= COVER_WIDTH_PX) sample *= 2
            val source = BitmapFactory.decodeFile(
                file.absolutePath,
                BitmapFactory.Options().apply { inSampleSize = sample },
            ) ?: return null
            coverBitmap(source)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * 앱 썸네일(BookThumbnailFrame)과 같이 2:3으로 가운데를 잘라 채우고, 모서리 반경은
     * 폭의 10%로 둥글린다. 위젯은 이 비트맵 비율대로 표지 폭을 잡는다(adjustViewBounds).
     */
    private fun coverBitmap(source: Bitmap): Bitmap {
        val output = Bitmap.createBitmap(COVER_WIDTH_PX, COVER_HEIGHT_PX, Bitmap.Config.ARGB_8888)
        val scale = maxOf(
            COVER_WIDTH_PX / source.width.toFloat(),
            COVER_HEIGHT_PX / source.height.toFloat(),
        )
        val matrix = Matrix().apply {
            setScale(scale, scale)
            postTranslate(
                (COVER_WIDTH_PX - source.width * scale) / 2f,
                (COVER_HEIGHT_PX - source.height * scale) / 2f,
            )
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
                .apply { setLocalMatrix(matrix) }
        }
        val radius = COVER_WIDTH_PX * 0.1f
        Canvas(output).drawRoundRect(
            RectF(0f, 0f, COVER_WIDTH_PX.toFloat(), COVER_HEIGHT_PX.toFloat()),
            radius,
            radius,
            paint,
        )
        source.recycle()
        return output
    }

    /**
     * 기본 표지의 제목 글자(2:3 투명 바탕에 흰 글자). 글자색은 레이아웃의 tint가,
     * 면 색은 배경 drawable이 라이트/다크에 맞춰 입힌다.
     */
    private fun placeholderTitle(title: String): Bitmap {
        val output = Bitmap.createBitmap(COVER_WIDTH_PX, COVER_HEIGHT_PX, Bitmap.Config.ARGB_8888)
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = COVER_WIDTH_PX * 0.13f
            typeface = Typeface.DEFAULT_BOLD
        }
        val padding = (COVER_WIDTH_PX * 0.1f).toInt()
        val width = COVER_WIDTH_PX - padding * 2
        val text = StaticLayout.Builder.obtain(title, 0, title.length, paint, width)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setMaxLines(5)
            .setEllipsize(TextUtils.TruncateAt.END)
            .build()
        val canvas = Canvas(output)
        canvas.translate(padding.toFloat(), (COVER_HEIGHT_PX - text.height) / 2f)
        text.draw(canvas)
        return output
    }
}
