import 'package:flutter/widgets.dart';

import '../../core/utils/search_match.dart';

/// [text]를 [query]와 일치하는 부분만 [matchStyle](기본: 굵게)로 바꾼 span
/// 목록으로 나눈다. 검색어가 없거나 일치하지 않으면 원문 한 덩어리다.
/// 바깥 `Text.rich`/`TextSpan`의 기본 스타일을 그대로 이어받는다.
List<TextSpan> searchHighlightSpans(
  String text,
  String query, {
  TextStyle matchStyle = const TextStyle(fontWeight: FontWeight.w800),
}) {
  final matches = findSearchMatches(text, query);
  if (matches.isEmpty) return [TextSpan(text: text)];
  final spans = <TextSpan>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    spans.add(
      TextSpan(text: text.substring(match.start, match.end), style: matchStyle),
    );
    cursor = match.end;
  }
  if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
  return spans;
}
