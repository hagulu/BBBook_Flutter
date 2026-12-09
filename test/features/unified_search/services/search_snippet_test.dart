import 'package:bbbook/features/unified_search/services/search_snippet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const text =
      '아침에 일어나 메일부터 확인하던 습관을 버리고 나니 하루가 달라졌다. '
      '오늘 읽은 장에서는 한 가지 일에 깊게 몰입하는 시간을 확보하는 것이 '
      '중요하다는 생각이 들었다. 알림을 끄고 두 시간씩 블록을 잡아 보기로 했다.';

  test('검색어가 뒤쪽에 있으면 검색어 앞 문맥부터 보여주고 앞뒤를 말줄임표로 표시한다', () {
    final snippet = buildSearchSnippet(
      text,
      '몰입',
      contextBefore: 12,
      maxLength: 40,
    );

    expect(snippet, startsWith(searchSnippetEllipsis));
    expect(snippet, endsWith(searchSnippetEllipsis));
    expect(snippet, contains('몰입'));
    // 검색어 앞 문맥이 붙는다(검색어로 바로 시작하지 않는다).
    expect(snippet.indexOf('몰입'), greaterThan(searchSnippetEllipsis.length));
    // 단어 중간에서 자르지 않는다.
    expect(snippet, contains('한 가지 일에 깊게 몰입하는'));
  });

  test('검색어가 앞쪽에 있으면 처음부터 보여주고 앞 말줄임표를 붙이지 않는다', () {
    final snippet = buildSearchSnippet(text, '메일', maxLength: 30);

    expect(snippet, startsWith('아침에 일어나 메일부터'));
    expect(snippet, endsWith(searchSnippetEllipsis));
  });

  test('본문이 짧으면 말줄임표 없이 전체를, 줄바꿈은 공백 하나로 합쳐 보여준다', () {
    expect(buildSearchSnippet('첫 줄\n\n  둘째 줄', '둘째'), '첫 줄 둘째 줄');
  });

  test('검색어가 본문에 없으면(제목만 일치) 본문 앞부분을 보여준다', () {
    final snippet = buildSearchSnippet(text, '제목에만', maxLength: 20);

    expect(snippet, startsWith('아침에'));
    expect(snippet, endsWith(searchSnippetEllipsis));
  });

  test('빈 본문은 빈 문자열이다', () {
    expect(buildSearchSnippet('  \n ', '몰입'), '');
  });
}
