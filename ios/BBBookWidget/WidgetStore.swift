import UIKit

/// 위젯에 보이는 책 한 권(앱이 만든 스냅샷 JSON의 `books` 항목,
/// `lib/features/home_widget/models/home_widget_snapshot.dart`).
struct WidgetBook: Codable, Hashable {
  let id: Int64
  let title: String
  let author: String?
  let pageLabel: String?
  let percent: Int?
  /// 앱의 쪽수 입력칸이 있는 책인지. false면 "쪽수" 버튼을 숨긴다(이전 스냅샷엔 없을 수 있음).
  let pageInput: Bool?
  let cover: String?
  /// 이 책을 발행한 기록 소유자(스냅샷 owner와 같은 값). 진입 주소에 싣는다.
  let owner: String?

  var canRecordPage: Bool { pageInput ?? true }
}

/// 앱이 마지막으로 발행한 위젯 내용. 위젯은 앱 DB를 직접 읽지 않고 이것만 그린다.
struct WidgetSnapshot: Codable {
  let state: String
  let owner: String
  let books: [WidgetBook]
  /// 위젯 테마(앱 설정): system(기기 설정 따름)·light·dark. 이전 스냅샷엔 없을 수 있음.
  let theme: String?

  var isSignedOut: Bool { state == "signedOut" }
  var isReady: Bool { state == "ready" && !books.isEmpty }

  /// 앱이 아직 한 번도 발행하지 않았으면 로그인 안내로 둔다(이전 사용자 정보 노출 방지).
  static let initial = WidgetSnapshot(state: "signedOut", owner: "", books: [], theme: nil)
}

/// 위젯 종류. 책 선택 상태는 종류마다 따로 유지한다(두 위젯을 함께 써도 서로 영향 없음).
enum WidgetKindKey: String {
  case reading
  case quick
}

/// 스냅샷 읽기와 위젯 종류별 책 선택 상태(App Group 저장소).
///
/// 선택한 책 id와 그때의 순번을 함께 저장해, 그 책이 완독·삭제로 목록에서 빠지면 같은
/// 순번에 들어온 다음 책을 보여준다. 계정이 바뀌면(owner 변경) 선택을 버리고 가장 최근에
/// 기록한 책(맨 앞)부터 보여준다.
enum WidgetStore {
  static let appGroupId = "group.com.hagulu.nook.bbbook"
  private static let snapshotKey = "home_widget.snapshot"
  private static let coverDirectoryName = "home_widget"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroupId) }

  static func snapshot() -> WidgetSnapshot {
    guard
      let raw = defaults?.string(forKey: snapshotKey),
      let data = raw.data(using: .utf8),
      let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    else { return .initial }
    return snapshot
  }

  /// [kind] 위젯이 지금 보여줄 순번. 결과를 다시 저장해 목록 순서가 바뀌어도 같은 책을 유지한다.
  static func resolveIndex(kind: WidgetKindKey, snapshot: WidgetSnapshot) -> Int? {
    let books = snapshot.books
    guard !books.isEmpty else { return nil }
    let defaults = defaults
    let index: Int
    if defaults?.string(forKey: key(kind, "owner")) != snapshot.owner {
      index = 0
    } else if
      let selected = defaults?.object(forKey: key(kind, "book")) as? NSNumber,
      let found = books.firstIndex(where: { $0.id == selected.int64Value })
    {
      index = found
    } else {
      let previous = defaults?.integer(forKey: key(kind, "index")) ?? 0
      index = books.indices.contains(previous) ? previous : 0
    }
    store(kind: kind, owner: snapshot.owner, bookId: books[index].id, index: index)
    return index
  }

  /// 화살표로 [step]만큼(앞 -1, 뒤 +1) 순환 이동한다.
  static func move(kind: WidgetKindKey, step: Int) {
    let snapshot = snapshot()
    let count = snapshot.books.count
    guard count > 1, let current = resolveIndex(kind: kind, snapshot: snapshot) else { return }
    let next = ((current + step) % count + count) % count
    store(kind: kind, owner: snapshot.owner, bookId: snapshot.books[next].id, index: next)
  }

  /// 표지 썸네일(앱이 공유 폴더에 만들어 둔 작은 JPEG). 없으면 기본 표지를 그린다.
  static func coverImage(named name: String?) -> UIImage? {
    guard
      let name, !name.contains("/"),
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroupId
      )
    else { return nil }
    let url = container
      .appendingPathComponent(coverDirectoryName, isDirectory: true)
      .appendingPathComponent(name)
    return UIImage(contentsOfFile: url.path)
  }

  private static func store(kind: WidgetKindKey, owner: String, bookId: Int64, index: Int) {
    defaults?.set(owner, forKey: key(kind, "owner"))
    defaults?.set(NSNumber(value: bookId), forKey: key(kind, "book"))
    defaults?.set(index, forKey: key(kind, "index"))
  }

  private static func key(_ kind: WidgetKindKey, _ name: String) -> String {
    "home_widget.\(kind.rawValue).\(name)"
  }
}

/// 위젯을 눌렀을 때 앱으로 보내는 주소(`lib/features/home_widget/models/home_widget_launch.dart`).
enum WidgetLink {
  static func url(action: String, book: WidgetBook? = nil, kind: WidgetKindKey) -> URL {
    var components = URLComponents()
    components.scheme = "bbbookwidget"
    components.host = "open"
    components.path = "/"
    var items = [URLQueryItem(name: "action", value: action)]
    if let book {
      items.append(URLQueryItem(name: "book", value: String(book.id)))
      // 기록 소유자: 계정이 바뀐 뒤 남은 오래된 진입을 앱이 거른다. 책과 같은
      // 스냅샷에서 읽은 값이라 계정 전환 중에도 섞이지 않는다.
      items.append(URLQueryItem(name: "owner", value: book.owner ?? ""))
    }
    items.append(URLQueryItem(name: "widget", value: kind.rawValue))
    components.queryItems = items
    return components.url!
  }
}
