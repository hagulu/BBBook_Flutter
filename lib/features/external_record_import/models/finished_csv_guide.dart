import '../data/finished_csv_importer.dart';

/// 독서 기록 CSV 필드 안내 한 줄(`my-import.md` CSV 형식 표 대응).
class FinishedCsvField {
  const FinishedCsvField({
    required this.name,
    required this.label,
    this.rule,
    this.required = false,
  });

  final String name;
  final String label;
  final String? rule;
  final bool required;
}

/// "독서 기록 가져오기" 화면의 CSV 형식·AI 프롬프트 내용.
/// 규칙은 [FinishedCsvImporter]의 검증 조건과 같게 유지한다.
abstract final class FinishedCsvGuide {
  static final header = FinishedCsvImporter.headers.join(',');

  static const fields = [
    FinishedCsvField(name: 'title', label: '도서 제목', required: true),
    FinishedCsvField(name: 'author', label: '저자'),
    FinishedCsvField(name: 'publisher', label: '출판사'),
    FinishedCsvField(
      name: 'isbn13',
      label: 'ISBN-13',
      rule: '하이픈·공백을 뺀 13자리 숫자',
    ),
    FinishedCsvField(name: 'total_pages', label: '총 페이지 수', rule: '양수만'),
    FinishedCsvField(
      name: 'status',
      label: '독서 상태',
      rule: 'WANT_TO_READ, READING, FINISHED, PAUSED, STOPPED / 비우면 FINISHED',
    ),
    FinishedCsvField(
      name: 'started_at',
      label: '시작일',
      rule: 'yyyy-MM-dd, 완독일 이전 / 읽고 싶어요면 저장 안 함, 형식은 항상 검사',
    ),
    FinishedCsvField(
      name: 'finished_at',
      label: '완독일',
      rule: 'yyyy-MM-dd, 완독일 때만 저장·비우면 오늘 / 형식은 항상 검사',
    ),
    FinishedCsvField(name: 'my_rating', label: '별점', rule: '0.5 ~ 5.0'),
    FinishedCsvField(name: 'short_review', label: '한줄 감상', rule: '최대 150자'),
    FinishedCsvField(
      name: 'source_type',
      label: '독서 매체',
      rule: 'PAPER_BOOK, EBOOK, AUDIO_BOOK',
    ),
    FinishedCsvField(
      name: 'platform_name',
      label: '플랫폼명',
      rule: '목록에 있으면 목록 이름, 없으면 직접 입력 / 최대 50자, 종이책은 무시',
    ),
    FinishedCsvField(
      name: 'difficulty',
      label: '난이도',
      rule: 'EASY, MODERATE, HARD',
    ),
    FinishedCsvField(
      name: 'discovery_source',
      label: '알게 된 경로',
      rule: '최대 50자',
    ),
    FinishedCsvField(
      name: 'is_masterpiece',
      label: '명작 여부',
      rule: 'true / false, 기본값 false',
    ),
    FinishedCsvField(
      name: 'reread_count',
      label: '회독 수',
      rule: '양의 정수, 기본 완독 1 · 그 외 0',
    ),
    FinishedCsvField(name: 'tags', label: '태그', rule: '| 로 구분, 태그당 15자·최대 10개'),
    FinishedCsvField(
      name: 'category',
      label: '장르',
      rule: '카테고리 코드만, 비우면 ISBN이 일치하는 책의 장르로 채움',
    ),
  ];

  static final prompt =
      '''
제공된 자료의 독서 기록을 아래 헤더의 CSV 파일로 변환해줘. 첫 줄은 이 헤더를 그대로 써.

$header

## 규칙

- 자료에서 확인되는 정보만 쓰고, 불확실하면 비워둬. `title`을 알 수 없는 항목은 제외해.
- 모든 행은 빈 칸을 포함해 헤더와 같은 수·순서의 칸을 가져야 해. 쉼표·큰따옴표·줄바꿈이 든 값은 큰따옴표로 감싸.
- `title`, `author`, `publisher`: 최대 255자
- `isbn13`: 하이픈 없는 13자리 숫자
- `total_pages`(종이책 기준), `reread_count`: 양의 정수
- `status`: `WANT_TO_READ`(읽고 싶어요), `READING`(읽는 중), `FINISHED`(완독), `PAUSED`(잠시 멈춤), `STOPPED`(읽기 중단) 중 하나를 코드만 입력. 자료로 판단할 수 없으면 비워둬 (완독으로 처리돼).
- `started_at`, `finished_at`: `yyyy-MM-dd`. `finished_at`은 완독한 책만 입력하고(비우면 오늘로 저장돼), 완독한 책은 시작일이 완독일보다 늦으면 안 돼. `WANT_TO_READ`면 두 날짜 모두 비워둬.
- `my_rating`: `0.5 ~ 5.0`, 소수점 첫째 자리까지
- `short_review`: 최대 150자, `discovery_source`(알게 된 경로): 최대 50자
- `source_type`: `PAPER_BOOK`, `EBOOK`, `AUDIO_BOOK` 중 하나
- `difficulty`: `EASY`, `MODERATE`, `HARD` 중 하나
- `is_masterpiece`: 인생책이면 `true`, 아니면 비워둬
- `platform_name`: 전자책·오디오북 플랫폼, 최대 50자. 아래 목록 중 하나로 유추되면 목록 이름 그대로, 아니면 자료에 적힌 이름 그대로 입력해.
  - `EBOOK`: `리디북스`, `밀리의서재`, `교보문고`, `예스24`, `알라딘`
  - `AUDIO_BOOK`: `윌라`, `밀리의서재`, `스토리텔`, `오디언`
- `tags`: `|`로 구분, 태그당 최대 15자·책당 최대 10개 (넘으면 줄이고 중요한 것만 추려)
- `category`: 아래 코드 중 하나를 영문 코드만 입력해. 책 정보로 장르를 명확히 유추할 수 있으면 자료에 없어도 채우고(이 컬럼만 유추 허용), 불확실하면 비워둬.
  - `HUMANITIES`(인문), `LITERATURE`(문학), `SOCIETY_POLITICS`(사회/정치), `ECONOMY`(경제), `SELF_HELP`(자기계발), `IT`(IT), `SCIENCE`(과학), `HISTORY`(역사), `BIOGRAPHY`(인물), `RELIGION`(종교), `ART`(예술), `ESSAY`(에세이), `TRAVEL`(여행), `COMIC`(만화), `HOME_LIVING`(가정/생활), `HEALTH_HOBBY`(건강/취미), `STUDY`(학습), `CHILD_YOUTH`(아동/청소년), `ETC`(기타)
- 한 파일에 기록은 최대 ${FinishedCsvImporter.maxDataRows}행. 넘으면 같은 헤더로 파일을 나눠.

**결과는 UTF-8 `.csv` 파일로 다운로드할 수 있게 제공하고, CSV 내용은 채팅에 출력하지 마.**'''
          .trim();
}
