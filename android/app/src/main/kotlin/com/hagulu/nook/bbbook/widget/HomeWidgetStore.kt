package com.hagulu.nook.bbbook.widget

import android.content.Context
import org.json.JSONObject
import java.io.File

/** 홈 화면 위젯에 보이는 책 한 권(앱이 만든 스냅샷 JSON의 `books` 항목). */
data class WidgetBook(
    val id: Long,
    val title: String,
    val author: String?,
    val pageLabel: String?,
    val percent: Int?,
    /** 앱의 쪽수 입력칸이 있는 책인지. false면 "쪽수" 버튼을 숨긴다. */
    val canRecordPage: Boolean,
    val coverFileName: String?,
    /** 스냅샷의 기록 소유자. 앱 진입 주소에 실어 계정이 바뀐 뒤의 오래된 진입을 거른다. */
    val owner: String,
)

/** 앱이 마지막으로 발행한 위젯 내용. 위젯은 앱 DB를 직접 읽지 않고 이것만 그린다. */
data class WidgetSnapshot(
    val state: String,
    val owner: String,
    val books: List<WidgetBook>,
    /** 위젯 바탕 불투명도(0~100%, 앱 설정). */
    val opacity: Int = 100,
    /** 위젯 테마(앱 설정): system(기기 설정 따름)·light·dark. */
    val theme: String = THEME_SYSTEM,
) {
    val isSignedOut get() = state == STATE_SIGNED_OUT
    val isReady get() = state == STATE_READY && books.isNotEmpty()

    companion object {
        const val STATE_READY = "ready"
        const val STATE_SIGNED_OUT = "signedOut"
        const val THEME_SYSTEM = "system"
        const val THEME_LIGHT = "light"
        const val THEME_DARK = "dark"

        /** 아직 앱이 한 번도 발행하지 않았으면 로그인 안내 상태로 둔다(이전 사용자 정보 노출 방지). */
        val initial = WidgetSnapshot(STATE_SIGNED_OUT, "", emptyList())
    }
}

/**
 * 위젯 스냅샷과 위젯별 책 선택 상태 저장소.
 *
 * 선택 상태는 위젯 인스턴스(appWidgetId)마다 따로 둔다 — 같은 종류든 다른 종류든 여러 위젯이
 * 각자 고른 책을 유지한다. 선택한 책 id와 그때의 순번을 함께 저장해, 그 책이 완독·삭제로
 * 목록에서 빠지면 같은 순번에 들어온 다음 책을 보여준다.
 */
object HomeWidgetStore {
    private const val PREFS = "bbbook_home_widget"
    private const val KEY_SNAPSHOT = "snapshot"
    private const val COVER_DIRECTORY = "home_widget"

    fun sharedDirectory(context: Context): File =
        File(context.filesDir, COVER_DIRECTORY).apply { mkdirs() }

    fun coverFile(context: Context, fileName: String): File? {
        if (fileName.contains('/') || fileName.contains("..")) return null
        val file = File(sharedDirectory(context), fileName)
        return if (file.isFile) file else null
    }

    /** 디스크까지 바로 쓴다(위젯 갱신 큐에서 불린다) — 로그아웃 직후 프로세스가 끝나도 남게. */
    fun saveSnapshot(context: Context, json: String) {
        prefs(context).edit().putString(KEY_SNAPSHOT, json).commit()
    }

    fun readSnapshot(context: Context): WidgetSnapshot {
        val raw = prefs(context).getString(KEY_SNAPSHOT, null) ?: return WidgetSnapshot.initial
        return try {
            val json = JSONObject(raw)
            val array = json.optJSONArray("books")
            val books = buildList {
                if (array != null) {
                    for (i in 0 until array.length()) {
                        val item = array.getJSONObject(i)
                        add(
                            WidgetBook(
                                id = item.getLong("id"),
                                title = item.optString("title"),
                                author = item.optNullableString("author"),
                                pageLabel = item.optNullableString("pageLabel"),
                                percent = if (item.isNull("percent")) null else item.optInt("percent"),
                                canRecordPage = item.optBoolean("pageInput", true),
                                coverFileName = item.optNullableString("cover"),
                                owner = json.optString("owner"),
                            ),
                        )
                    }
                }
            }
            WidgetSnapshot(
                state = json.optString("state", WidgetSnapshot.STATE_SIGNED_OUT),
                owner = json.optString("owner"),
                books = books,
                opacity = json.optInt("opacity", 100).coerceIn(0, 100),
                theme = json.optString("theme", WidgetSnapshot.THEME_SYSTEM),
            )
        } catch (_: Exception) {
            WidgetSnapshot.initial
        }
    }

    /** 위젯 [appWidgetId]가 지금 보여줄 책의 순번. 결과를 다시 저장해 다음 순서 변경에도 유지한다. */
    fun resolveIndex(context: Context, appWidgetId: Int, snapshot: WidgetSnapshot): Int {
        val books = snapshot.books
        if (books.isEmpty()) return -1
        val prefs = prefs(context)
        val storedOwner = prefs.getString(ownerKey(appWidgetId), null)
        val index = if (storedOwner != snapshot.owner) {
            // 처음 놓인 위젯이거나 계정이 바뀌었다: 가장 최근에 기록한 책(맨 앞)부터.
            0
        } else {
            val selectedId = prefs.getLong(bookKey(appWidgetId), Long.MIN_VALUE)
            val found = books.indexOfFirst { it.id == selectedId }
            if (found >= 0) {
                found
            } else {
                // 보던 책이 목록에서 빠졌다: 그 자리에 들어온 다음 책(끝이었으면 처음 책).
                val previous = prefs.getInt(indexKey(appWidgetId), 0)
                if (previous in books.indices) previous else 0
            }
        }
        store(context, appWidgetId, snapshot.owner, books[index].id, index)
        return index
    }

    /** 화살표로 [step]만큼(앞 -1, 뒤 +1) 순환 이동한다. */
    fun move(context: Context, appWidgetId: Int, step: Int) {
        val snapshot = readSnapshot(context)
        val books = snapshot.books
        if (books.size <= 1) return
        val current = resolveIndex(context, appWidgetId, snapshot)
        val next = Math.floorMod(current + step, books.size)
        store(context, appWidgetId, snapshot.owner, books[next].id, next)
    }

    fun clearSelection(context: Context, appWidgetIds: IntArray) {
        val editor = prefs(context).edit()
        for (id in appWidgetIds) {
            editor.remove(ownerKey(id)).remove(bookKey(id)).remove(indexKey(id))
        }
        editor.apply()
    }

    private fun store(context: Context, appWidgetId: Int, owner: String, bookId: Long, index: Int) {
        prefs(context).edit()
            .putString(ownerKey(appWidgetId), owner)
            .putLong(bookKey(appWidgetId), bookId)
            .putInt(indexKey(appWidgetId), index)
            .apply()
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun ownerKey(id: Int) = "owner_$id"
    private fun bookKey(id: Int) = "book_$id"
    private fun indexKey(id: Int) = "index_$id"

    private fun JSONObject.optNullableString(name: String): String? =
        if (isNull(name)) null else optString(name).ifEmpty { null }
}
