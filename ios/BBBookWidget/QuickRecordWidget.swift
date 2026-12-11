import SwiftUI
import WidgetKit

/// 빠른 기록형 위젯 "빠른 독서 기록". Medium.
/// 위 책 정보 행, 아래 기능 버튼 한 행. 기록은 위젯에서 직접 하지 않고 앱의 기존 쪽수 입력·메모 작성·완독 처리로 연결한다.
struct QuickRecordWidget: Widget {
  let kind = "QuickRecordWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BookTimelineProvider(kind: .quick)) { entry in
      QuickRecordWidgetView(entry: entry)
        .widgetBackground()
        .widgetColorScheme(entry.colorScheme)
    }
    .configurationDisplayName("빠른 독서 기록")
    .description("쪽수·메모·완독을 바로 기록해요.")
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabled()
  }
}

struct QuickRecordWidgetView: View {
  let entry: BookEntry

  var body: some View {
    switch entry.content {
    case let .book(book, cover, position, total):
      // 위: 읽는 중 · [이전] 순번/권수 [다음] / 가운데: 표지 + 책 정보(아래쪽 정렬) /
      // 아래: 기능 버튼 한 행
      VStack(alignment: .leading, spacing: 0) {
        WidgetHeader(kind: .quick, position: position, total: total)
          .padding(.trailing, 4)
        Link(destination: WidgetLink.url(action: "detail", book: book, kind: .quick)) {
          HStack(alignment: .bottom, spacing: 12) {
            WidgetCover(image: cover, title: book.title, height: 66)
            VStack(alignment: .leading, spacing: 0) {
              Text(book.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(WidgetColors.textStrong)
                .lineLimit(1)
              if let author = book.author, !author.isEmpty {
                Text(author)
                  .font(.system(size: 13))
                  .foregroundStyle(WidgetColors.textMuted)
                  .lineLimit(1)
                  .padding(.top, 3)
              }
              WidgetProgressBlock(book: book, fontSize: 15)
                .padding(.top, 6)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .padding(.trailing, 12)
        HStack(spacing: 6) {
          actions(for: book)
        }
        .frame(height: 36)
        .padding(.top, 8)
        .padding(.trailing, 12)
      }
      .padding(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 4))
      .widgetURL(WidgetLink.url(action: "detail", book: book, kind: .quick))
    default:
      WidgetMessageView(content: entry.content, kind: .quick)
    }
  }

  @ViewBuilder
  private func actions(for book: WidgetBook) -> some View {
    // 앱에 쪽수 입력칸이 없는 책(전체 쪽수를 모름)은 버튼을 숨긴다.
    if book.canRecordPage {
      actionButton(.bookOpen, "쪽수", "쪽수 기록", action: "page", book: book)
    }
    actionButton(.noteBlank, "메모", "메모 작성", action: "memo", book: book)
    actionButton(.checkCircle, "완독", "완독 처리", action: "finish", book: book)
  }

  private func actionButton(
    _ icon: WidgetIcon, _ label: String, _ accessibility: String, action: String, book: WidgetBook
  ) -> some View {
    Link(destination: WidgetLink.url(action: action, book: book, kind: .quick)) {
      HStack(spacing: 6) {
        icon.image(size: 20, color: WidgetColors.accent)
        Text(label)
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(WidgetColors.textStrong)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(WidgetColors.buttonFill)
      )
    }
    .accessibilityLabel(accessibility)
  }
}

