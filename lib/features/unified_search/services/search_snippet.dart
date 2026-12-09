import '../../../core/utils/preview_text.dart';
import '../../../core/utils/search_match.dart';

/// 생략 표시. 줄 수 제한(`maxLines`)으로 잘릴 때 Flutter가 붙이는 말줄임과
/// 같은 문자를 쓴다.
const searchSnippetEllipsis = '…';

/// 검색 결과 본문 미리보기. 본문 앞부분을 그냥 자르지 않고, 검색어가 처음
/// 나오는 곳을 중심으로 앞쪽 문맥 [contextBefore]자 정도부터 [maxLength]자까지
/// 보여준다(검색엔진 결과처럼). 잘린 앞뒤는 [searchSnippetEllipsis]로 표시한다.
///
/// 줄바꿈·연속 공백은 한 칸으로 합친다. 자르는 지점이 단어 중간이면 가까운
/// 공백까지 물러나 단어가 잘리지 않게 한다. 검색어가 없으면(예: 독후감 제목만
/// 일치) 본문 앞부분을 보여준다. 표시 줄 수는 위젯의 `maxLines`가 맡는다.
String buildSearchSnippet(
  String text,
  String query, {
  int contextBefore = 24,
  int maxLength = 140,
}) {
  final flat = flattenPreviewText(text) ?? '';
  if (flat.isEmpty) return '';
  final matches = findSearchMatches(flat, query);

  var start = 0;
  if (matches.isNotEmpty) {
    final matchStart = matches.first.start;
    if (matchStart > contextBefore) {
      start = matchStart - contextBefore;
      // 단어 중간에서 시작하지 않도록 바로 뒤의 공백 다음부터 시작한다
      // (검색어를 넘어가면 그대로 둔다).
      final space = flat.indexOf(' ', start);
      if (space >= 0 && space < matchStart) start = space + 1;
    }
  }

  var end = start + maxLength;
  if (end >= flat.length) {
    end = flat.length;
  } else {
    // 단어 중간에서 끝나지 않도록 직전 공백까지 물러난다.
    final space = flat.lastIndexOf(' ', end);
    if (space > start) end = space;
  }

  final body = flat.substring(start, end).trim();
  return '${start > 0 ? searchSnippetEllipsis : ''}'
      '$body'
      '${end < flat.length ? searchSnippetEllipsis : ''}';
}
