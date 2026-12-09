import 'package:bbbook/core/utils/search_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('findSearchMatches', () {
    test('대소문자를 무시하고 겹치지 않는 일치 구간을 앞에서부터 모두 찾는다', () {
      expect(findSearchMatches('Deep work, DEEP focus', 'deep'), [
        (start: 0, end: 4),
        (start: 11, end: 15),
      ]);
      expect(findSearchMatches('aaaa', 'aa'), [
        (start: 0, end: 2),
        (start: 2, end: 4),
      ]);
    });

    test('검색어 앞뒤 공백은 무시하고, 빈 검색어나 불일치는 빈 목록이다', () {
      expect(findSearchMatches('몰입의 시간', ' 몰입 '), [(start: 0, end: 2)]);
      expect(findSearchMatches('몰입의 시간', '   '), isEmpty);
      expect(findSearchMatches('몰입의 시간', '집중'), isEmpty);
    });
  });

  test('containsSearchQuery는 null·빈 검색어를 불일치로 본다', () {
    expect(containsSearchQuery('Atomic Habits', 'habit'), isTrue);
    expect(containsSearchQuery(null, 'habit'), isFalse);
    expect(containsSearchQuery('Atomic Habits', ''), isFalse);
  });

  test('sqlLikeContainsPattern은 LIKE 특수 문자를 이스케이프한다', () {
    expect(sqlLikeContainsPattern(' 몰입 '), '%몰입%');
    expect(sqlLikeContainsPattern('100%_완독\\'), r'%100\%\_완독\\%');
  });
}
