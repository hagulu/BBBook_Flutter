import SwiftUI
import WidgetKit

/// 정보 표시형 위젯 "지금 읽는 책". Medium(기본, 4칸 폭)·Small(정사각형).
/// 화살표를 뺀 영역을 누르면 표시된 책의 기록 상세로 간다.
struct ReadingBookWidget: Widget {
  let kind = "ReadingBookWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BookTimelineProvider(kind: .reading)) { entry in
      ReadingBookWidgetView(entry: entry)
        .widgetBackground()
        .widgetColorScheme(entry.colorScheme)
    }
    .configurationDisplayName("지금 읽는 책")
    .description("읽는 중인 책과 진행률을 보여줘요.")
    .supportedFamilies([.systemMedium, .systemSmall])
    .contentMarginsDisabled()
  }
}

struct ReadingBookWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: BookEntry

  var body: some View {
    switch entry.content {
    case let .book(book, cover, position, total):
      Group {
        if family == .systemSmall {
          square(book: book, cover: cover, position: position, total: total)
        } else {
          wide(book: book, cover: cover, position: position, total: total)
        }
      }
      .widgetURL(WidgetLink.url(action: "detail", book: book, kind: .reading))
    default:
      WidgetMessageView(content: entry.content, kind: .reading)
    }
  }

  /// 위: 읽는 중·전환 / 가운데: 표지·제목·저자 / 아래: 쪽수·진행률·바
  private func square(book: WidgetBook, cover: UIImage?, position: Int, total: Int) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      WidgetHeader(kind: .reading, position: position, total: total)
      HStack(alignment: .top, spacing: 8) {
        WidgetCover(image: cover, title: book.title, height: 72)
        WidgetTitleBlock(book: book, titleSize: 14)
      }
      .padding(.top, 2)
      .padding(.trailing, 6)
      Spacer(minLength: 4)
      WidgetProgressBlock(book: book)
        .padding(.trailing, 6)
    }
    .padding(EdgeInsets(top: 4, leading: 14, bottom: 14, trailing: 6))
  }

  /// 빠른 독서 기록의 위 행과 같은 책 정보 행(기본 크기).
  private func wide(book: WidgetBook, cover: UIImage?, position: Int, total: Int) -> some View {
    BookInfoRow(
      kind: .reading, book: book, cover: cover, position: position, total: total,
      coverHeight: 118)
      .padding(.vertical, 14)
  }
}
