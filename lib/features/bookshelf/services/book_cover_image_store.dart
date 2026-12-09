import '../../../core/storage/local_image_store.dart';

/// 책 표지 이미지의 로컬 파일 저장소.
///
/// 사용자가 고른 표지와, 책장에 있는 책의 서버 표지(검색 API 썸네일·업로드
/// 표지) 사본을 보관한다. 서버 표지 사본은 캐시가 아니라 보관 대상이다 —
/// 책이 책장에 있는 한 지우지 않고, 어떤 책도 참조하지 않게 된 파일만
/// 정리한다(`BookshelfRepository.storeShelfCovers`).
///
/// 저장한 상대 경로는 로컬 저장 모드에서 `user_book.cover_image_url`에
/// 그대로 들어간다. 서버로 나가는 경로는 로컬 모드에서 모두 막혀 있어 이
/// 값이 그대로 서버로 전송될 일은 없다([BookRecordRepository] 참고) —
/// 서버 저장 모드로 되돌릴 때는 Import가 이 파일을 업로드하고 값을 서버
/// URL로 바꾼다(`RecordImportSnapshotBuilder`).
///
/// **서버 저장 모드에서도 이 폴더의 파일이 참조된다.** 표지를 서버에
/// 올린 책은 `user_book.local_cover_path`(+ 짝이 되는 `local_cover_url`)로
/// 이 사본을 계속 가리켜, 표지를 다시 내려받지 않고 오프라인에서도
/// 보여준다([BookshelfDao] `_rowToBookItem`) — 그래서 orphan 정리는
/// `cover_image_url`뿐 아니라 `local_cover_path`도 참조로 함께 센다
/// (`BookshelfDao.getReferencedCoverPaths`).
final bookCoverImageStore = LocalImageStore(
  directoryName: 'book_covers',
  logLabel: '책 표지',
);
