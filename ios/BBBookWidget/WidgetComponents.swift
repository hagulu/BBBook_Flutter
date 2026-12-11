import AppIntents
import SwiftUI
import WidgetKit

/// "읽는 중" 문구와 좌우 전환(한 권뿐이면 전환·순번 숨김).
struct WidgetHeader: View {
  let kind: WidgetKindKey
  let position: Int
  let total: Int
  var showsLabel = true

  var body: some View {
    HStack(spacing: 0) {
      if showsLabel {
        Text("읽는 중")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(WidgetColors.accent)
          .lineLimit(1)
      }
      Spacer(minLength: 4)
      BookSwitcher(kind: kind, position: position, total: total)
    }
    .frame(minHeight: 34)
  }
}

struct BookSwitcher: View {
  let kind: WidgetKindKey
  let position: Int
  let total: Int

  var body: some View {
    if total > 1 {
      HStack(spacing: 0) {
        Button(intent: SwitchBookIntent(kind: kind, step: -1)) {
          WidgetIcon.caretLeft.image(size: 20, color: WidgetColors.textMuted)
            .frame(width: 36, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("이전 책")

        Text("\(position)/\(total)")
          .font(.system(size: 14).monospacedDigit())
          .foregroundStyle(WidgetColors.textMuted)
          .frame(minWidth: 30)

        Button(intent: SwitchBookIntent(kind: kind, step: 1)) {
          WidgetIcon.caretRight.image(size: 20, color: WidgetColors.textMuted)
            .frame(width: 36, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("다음 책")
      }
    }
  }
}

/// 책 표지. 앱 썸네일과 같은 2:3 비율, 모서리 반경은 폭의 10%.
/// 표지가 없으면 앱 기본 표지처럼 옅은 면 위에 제목을 둔다.
struct WidgetCover: View {
  let image: UIImage?
  let title: String
  let height: CGFloat

  var body: some View {
    let width = height * 2 / 3
    ZStack {
      if let image {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
      } else {
        WidgetColors.coverFill
        Text(title)
          .font(.system(size: max(9, width * 0.13), weight: .bold))
          .foregroundStyle(WidgetColors.textStrong)
          .multilineTextAlignment(.center)
          .lineLimit(5)
          .padding(width * 0.1)
      }
    }
    .frame(width: width, height: height)
    .clipShape(RoundedRectangle(cornerRadius: width * 0.1, style: .continuous))
    .accessibilityHidden(true)
  }
}

/// 지금 읽는 책(Medium)의 책 정보 행: 2:3 표지 / 제목·저자 + [이전] 순번/권수 [다음] /
/// 쪽수·진행률, 진행 바. 화살표를 뺀 곳을 누르면 이 책의 기록 상세.
struct BookInfoRow: View {
  let kind: WidgetKindKey
  let book: WidgetBook
  let cover: UIImage?
  let position: Int
  let total: Int
  let coverHeight: CGFloat

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Link(destination: WidgetLink.url(action: "detail", book: book, kind: kind)) {
        WidgetCover(image: cover, title: book.title, height: coverHeight)
      }
      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .center, spacing: 4) {
          Link(destination: WidgetLink.url(action: "detail", book: book, kind: kind)) {
            VStack(alignment: .leading, spacing: 3) {
              Text(book.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(WidgetColors.textStrong)
                .lineLimit(1)
              if let author = book.author, !author.isEmpty {
                Text(author)
                  .font(.system(size: 13))
                  .foregroundStyle(WidgetColors.textMuted)
                  .lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          BookSwitcher(kind: kind, position: position, total: total)
        }
        Link(destination: WidgetLink.url(action: "detail", book: book, kind: kind)) {
          WidgetProgressBlock(book: book, fontSize: 14)
            .padding(.top, 8)
            .padding(.trailing, 8)
        }
      }
    }
    .padding(.leading, 16)
    .padding(.trailing, 8)
  }
}

/// 제목·저자. 길면 말줄임.
struct WidgetTitleBlock: View {
  let book: WidgetBook
  var titleSize: CGFloat = 15
  var titleLines = 2

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(book.title)
        .font(.system(size: titleSize, weight: .bold))
        .foregroundStyle(WidgetColors.textStrong)
        .lineLimit(titleLines)
        .truncationMode(.tail)
      if let author = book.author, !author.isEmpty {
        Text(author)
          .font(.system(size: 12))
          .foregroundStyle(WidgetColors.textMuted)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// 현재 쪽/전체 쪽, 진행률(%)과 가는 진행 바. 전체 쪽수를 모르면 %와 바를 숨긴다.
struct WidgetProgressBlock: View {
  let book: WidgetBook
  var fontSize: CGFloat = 12

  var body: some View {
    VStack(spacing: 5) {
      HStack(spacing: 6) {
        pageText(book.pageLabel ?? "")
          .font(.system(size: fontSize).monospacedDigit())
          .foregroundStyle(WidgetColors.textBody)
          .lineLimit(1)
        Spacer(minLength: 0)
        if let percent = book.percent {
          Text("\(percent)%")
            .font(.system(size: fontSize, weight: .bold).monospacedDigit())
            .foregroundStyle(WidgetColors.progress)
        }
      }
      if let percent = book.percent {
        WidgetProgressLine(fraction: Double(percent) / 100)
      }
    }
  }
}

struct WidgetProgressLine: View {
  let fraction: Double

  var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(WidgetColors.track)
        Capsule()
          .fill(WidgetColors.progress)
          .frame(width: proxy.size.width * min(max(fraction, 0), 1))
      }
    }
    .frame(height: 4)
    .accessibilityLabel("독서 진행률")
    .accessibilityValue("\(Int((fraction * 100).rounded()))%")
  }
}

/// 빈 상태·로그인 전 안내(두 줄).
struct WidgetMessageView: View {
  let content: BookEntry.Content
  let kind: WidgetKindKey

  var body: some View {
    let signedOut: Bool = {
      if case .signedOut = content { return true }
      return false
    }()
    VStack(spacing: 2) {
      Text(signedOut ? "로그인하면 읽는 중인 책이 보여요" : "읽는 중인 책이 없어요")
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(WidgetColors.textStrong)
        .multilineTextAlignment(.center)
        .lineLimit(2)
      Text(signedOut ? "북꾸러미 열기" : "내 서재로 가기")
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(WidgetColors.accent)
        .lineLimit(1)
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .widgetURL(WidgetLink.url(action: signedOut ? "app" : "library", kind: kind))
  }
}

extension View {
  /// 앱 배경색 위젯 바탕(라이트/다크 대응).
  /// 앱 설정의 위젯 테마를 입힌다(nil이면 기기 설정을 따른다). 바탕까지 포함하도록
  /// `widgetBackground()` 바깥에 둔다.
  @ViewBuilder
  func widgetColorScheme(_ scheme: ColorScheme?) -> some View {
    if let scheme {
      environment(\.colorScheme, scheme)
    } else {
      self
    }
  }

  func widgetBackground() -> some View {
    containerBackground(for: .widget) { WidgetColors.background }
  }
}

/// "120 / 300쪽"·"120쪽"에서 현재 쪽 숫자를 굵게 한다.
func pageText(_ label: String) -> Text {
  let digits = label.prefix { $0.isNumber || $0 == "," }
  guard !digits.isEmpty else { return Text(label) }
  return Text(String(digits)).bold() + Text(String(label.dropFirst(digits.count)))
}
