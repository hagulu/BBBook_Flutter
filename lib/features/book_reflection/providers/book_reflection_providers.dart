import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/policy/attachment_limit_policy.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../auth/providers/auth_providers.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../record_sync/providers/record_sync_providers.dart';
import '../data/book_reflection_api.dart';
import '../data/book_reflection_dao.dart';
import '../data/book_reflection_repository.dart';
import '../models/book_reflection.dart';

final bookReflectionDaoProvider = Provider<BookReflectionDao>((ref) {
  return const BookReflectionDao();
});

final bookReflectionApiProvider = Provider<BookReflectionApi>((ref) {
  return BookReflectionApi(
    apiClient: ref.watch(apiClientProvider),
    attachmentLimitPolicy: ref.watch(attachmentLimitPolicyProvider),
  );
});

final bookReflectionRepositoryProvider = Provider<BookReflectionRepository>((
  ref,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return BookReflectionRepository(
    // 서버 반영이 확정되면 동기화 버전을 올려 목록(dirty 표시)과 공개 독후감
    // 배지가 최신 상태로 다시 계산되게 한다.
    onPushConfirmed: () {
      if (disposed) return;
      ref.read(bookReflectionSyncVersionProvider.notifier).state++;
    },
    api: ref.watch(bookReflectionApiProvider),
    // 최초 기록 전체 조회(`/api/me/records`)를 독후감 전체 동기화에도
    // 그대로 재사용한다(record_sync 기능이 이미 그 API를 감싸고 있다).
    recordSyncApi: ref.watch(recordSyncApiProvider),
    bookshelfRepository: ref.watch(bookshelfRepositoryProvider),
    dao: ref.watch(bookReflectionDaoProvider),
  );
});

/// 동기화로 로컬 DB가 실제로 바뀌었을 때만 값을 올려 독후감 목록/상세
/// Provider를 무효화한다(변경 없는 증분 동기화는 재조회를 생략) —
/// `bookNoteSyncVersionProvider`와 같은 역할.
final bookReflectionSyncVersionProvider = StateProvider<int>((ref) => 0);

/// 독후감 동기화 실행/상태 관리(최초엔 전체 동기화, 이후엔 증분 동기화).
/// `/api/me/reflections/sync/changes`는 책 단위가 아닌 계정 전체를
/// 대상으로 하므로 이 컨트롤러도 책 하나에 매이지 않는 전역 상태다.
class BookReflectionSyncController extends AsyncNotifier<DateTime?> {
  late BookReflectionRepository _repository;
  Future<void>? _inFlight;
  bool _disposed = false;

  @override
  FutureOr<DateTime?> build() async {
    ref.onDispose(() => _disposed = true);
    _repository = ref.watch(bookReflectionRepositoryProvider);
    return _repository.getLastSyncedAtReflection();
  }

  /// 당겨서 새로고침 등 겹쳐 호출돼도 진행 중인 동기화 Future를 그대로
  /// 공유해, 중복 네트워크 요청과 상태 덮어쓰기를 막는다.
  Future<void> syncNow({bool userInitiated = false}) {
    if (_inFlight == null && userInitiated) {
      ref.read(apiClientProvider).requestUserRetry();
    }
    return _inFlight ??= _runSync().whenComplete(() => _inFlight = null);
  }

  Future<void> _runSync() async {
    final ownerUserId = ref.read(recordOwnerIdProvider);
    if (ownerUserId == null) return;

    state = const AsyncValue<DateTime?>.loading().copyWithPrevious(state);
    try {
      final changed = await _repository.sync(ownerUserId: ownerUserId);
      final syncedAt = await _repository.getLastSyncedAtReflection();
      if (_disposed) return;
      state = AsyncValue.data(syncedAt);
      if (changed) {
        ref.read(bookReflectionSyncVersionProvider.notifier).state++;
      }
    } catch (e, st) {
      if (_disposed) return;
      state = AsyncValue<DateTime?>.error(e, st).copyWithPrevious(state);
    }
  }
}

final bookReflectionSyncControllerProvider =
    AsyncNotifierProvider<BookReflectionSyncController, DateTime?>(
      BookReflectionSyncController.new,
    );

final bookReflectionListProvider = FutureProvider.autoDispose
    .family<List<BookReflection>, int>((ref, userBookId) async {
      final ownerUserId = ref.watch(recordOwnerIdProvider);
      if (ownerUserId == null) return const [];
      ref.watch(bookReflectionSyncVersionProvider);
      final reflections = await ref
          .watch(bookReflectionRepositoryProvider)
          .findByUserBook(ownerUserId: ownerUserId, userBookId: userBookId);
      // 관리자 숨김 처리된 독후감은 목록에 노출하지 않는다.
      return reflections.where((reflection) => !reflection.isHidden).toList();
    });

class BookReflectionDetailArgs {
  const BookReflectionDetailArgs({
    required this.ownerUserId,
    required this.userBookId,
    required this.reflectionId,
  });

  final int ownerUserId;
  final int userBookId;
  final int reflectionId;

  @override
  bool operator ==(Object other) {
    return other is BookReflectionDetailArgs &&
        other.ownerUserId == ownerUserId &&
        other.userBookId == userBookId &&
        other.reflectionId == reflectionId;
  }

  @override
  int get hashCode => Object.hash(ownerUserId, userBookId, reflectionId);
}

final bookReflectionDetailProvider = FutureProvider.autoDispose
    .family<BookReflection?, BookReflectionDetailArgs>((ref, args) async {
      final currentUserId = ref.watch(recordOwnerIdProvider);
      if (currentUserId != args.ownerUserId) return null;
      ref.watch(bookReflectionSyncVersionProvider);
      return ref
          .watch(bookReflectionRepositoryProvider)
          .findDetail(
            ownerUserId: args.ownerUserId,
            userBookId: args.userBookId,
            reflectionId: args.reflectionId,
          );
    });

/// 독후감 본문 이미지의 "서버 URL → 로컬 사본 상대 경로" 매칭.
///
/// 조회/편집 화면이 이 값으로 서버 이미지 대신 로컬 파일을 먼저 보여준다.
/// 아직 내려받지 못한 이미지는 매칭이 없어 서버 URL로 표시되고, 동기화
/// 이후 `BookReflectionRepository.hydrateLocalImages()`가 사본을 만들면
/// 다음 조회부터 로컬 파일을 쓴다.
final reflectionLocalImagesProvider = FutureProvider.autoDispose
    .family<Map<String, String>, int>((ref, reflectionId) async {
      ref.watch(bookReflectionSyncVersionProvider);
      final repository = ref.watch(bookReflectionRepositoryProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      // 이 독후감의 이미지만 지금 확보한다(전체 일괄 다운로드는 하지 않는다).
      // 받는 동안에는 서버 URL로 보이고, 받고 나면 매칭을 다시 읽어 로컬
      // 파일로 바뀐다.
      unawaited(
        repository.ensureImagesForReflection(reflectionId).then((downloaded) {
          if (downloaded && !disposed) ref.invalidateSelf();
        }),
      );
      return repository.findLocalImagePaths(reflectionId);
    });
