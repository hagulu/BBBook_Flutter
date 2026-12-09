/// 검색어 일치 위치 찾기·SQL LIKE 패턴 만들기. 통합 검색의 책·노트·독후감
/// 결과가 같은 기준(대소문자 무시, 겹치지 않는 부분 문자열)으로 강조한다.
library;

/// [text] 안에서 [query]와 일치하는 구간들(대소문자 무시, 겹치지 않음, 앞에서부터).
/// [query]가 비어 있으면 빈 목록.
List<({int start, int end})> findSearchMatches(String text, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty || text.isEmpty) return const [];
  final haystack = text.toLowerCase();
  // 소문자 변환으로 길이가 바뀌는 문자(일부 특수 문자)가 섞이면 위치가
  // 원문과 어긋나므로 강조하지 않는다.
  if (haystack.length != text.length) return const [];
  final matches = <({int start, int end})>[];
  var from = 0;
  while (true) {
    final index = haystack.indexOf(needle, from);
    if (index < 0) break;
    matches.add((start: index, end: index + needle.length));
    from = index + needle.length;
  }
  return matches;
}

/// [text]가 [query]를 포함하는지(대소문자 무시). [query]가 비어 있으면 false.
bool containsSearchQuery(String? text, String query) {
  final needle = query.trim().toLowerCase();
  if (text == null || needle.isEmpty) return false;
  return text.toLowerCase().contains(needle);
}

/// "포함" 검색용 SQL LIKE 패턴. `%`·`_`·`\`를 이스케이프하므로 쿼리에
/// 반드시 `ESCAPE '\'`를 함께 써야 한다.
String sqlLikeContainsPattern(String query) {
  final escaped = query
      .trim()
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
  return '%$escaped%';
}
