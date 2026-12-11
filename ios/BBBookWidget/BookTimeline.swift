import SwiftUI
import WidgetKit

/// 위젯 한 번 그릴 내용.
struct BookEntry: TimelineEntry {
  enum Content {
    case book(WidgetBook, cover: UIImage?, position: Int, total: Int)
    case empty
    case signedOut
  }

  let date: Date
  let content: Content
  /// 앱 설정의 위젯 테마. nil이면 기기 설정을 따른다.
  var colorScheme: ColorScheme? = nil

  static let sample = BookEntry(
    date: .now,
    content: .book(
      WidgetBook(
        id: 0, title: "북꾸러미", author: "북꾸러미 편집부", pageLabel: "120 / 300쪽", percent: 40,
        pageInput: true, cover: nil, owner: nil
      ),
      // 위젯 고르기 미리보기용 가상 책 표지.
      cover: UIImage(named: "preview_cover"), position: 1, total: 3
    )
  )
}

/// 앱이 발행한 스냅샷으로 위젯 내용을 만든다. 앱이 내용을 바꿀 때마다
/// `WidgetCenter.reloadAllTimelines()`로 다시 부르므로 스스로 새로 고치지 않는다.
struct BookTimelineProvider: TimelineProvider {
  let kind: WidgetKindKey

  func placeholder(in context: Context) -> BookEntry { .sample }

  func getSnapshot(in context: Context, completion: @escaping (BookEntry) -> Void) {
    completion(context.isPreview ? .sample : currentEntry())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BookEntry>) -> Void) {
    completion(Timeline(entries: [currentEntry()], policy: .never))
  }

  private func currentEntry() -> BookEntry {
    let snapshot = WidgetStore.snapshot()
    let scheme: ColorScheme? =
      switch snapshot.theme {
      case "light": .light
      case "dark": .dark
      default: nil
      }
    guard snapshot.isReady, let index = WidgetStore.resolveIndex(kind: kind, snapshot: snapshot)
    else {
      return BookEntry(
        date: .now, content: snapshot.isSignedOut ? .signedOut : .empty, colorScheme: scheme)
    }
    let book = snapshot.books[index]
    return BookEntry(
      date: .now,
      content: .book(
        book,
        cover: WidgetStore.coverImage(named: book.cover),
        position: index + 1,
        total: snapshot.books.count
      ),
      colorScheme: scheme
    )
  }
}
