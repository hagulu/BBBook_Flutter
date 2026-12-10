import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_notifier.dart';
import '../../auth/providers/auth_state.dart';
import '../../book_note/providers/book_note_providers.dart';
import '../../book_reflection/providers/book_reflection_providers.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../tag/providers/tag_providers.dart';

final logoutRecordSyncProvider = Provider<LogoutRecordSync>(
  (ref) => LogoutRecordSync(ref),
);

/// 로그아웃 직전의 최선 노력 동기화.
///
/// 로그아웃은 기록을 지우지 않으므로 이 동기화가 실패해도 잃는 것이 없다 —
/// 남은 미전송 변경은 같은 계정으로 다시 로그인하면 이어서 올라간다. 그래서
/// 결과를 확인하거나 사용자에게 묻지 않고, 시간 제한 안에서 한 번 시도한 뒤
/// 어떤 결과든 로그아웃을 이어 가게 한다. 순서는 백그라운드 동기화와 같다 —
/// 하위 기록은 부모 책의 서버 반영을 전제로 하므로 앞 단계가 실패하면 뒤
/// 단계를 건너뛴다.
class LogoutRecordSync {
  LogoutRecordSync(this.ref);

  final Ref ref;

  /// 로그아웃 대기가 길어지지 않게 두는 상한. 시간이 지나면 이미 시작한
  /// 요청은 그대로 두되(세션 세대가 바뀌어 응답은 버려진다) 뒤 단계는 더
  /// 시작하지 않고 로그아웃한다.
  static const _timeout = Duration(seconds: 8);

  /// 지금 올릴 수 있는 인증 상태인지. 인증이 만료됐거나(토큰 없음) 계정 없이
  /// 쓰는 중이면 서버로 나갈 수 없으므로 시도하지 않는다.
  bool get canSync {
    final auth = ref.read(authNotifierProvider);
    return auth.status == AuthStatus.authenticated && !auth.requiresLogin;
  }

  /// 예외를 던지지 않는다.
  Future<void> syncBeforeLogout() async {
    if (!canSync) return;
    final stopwatch = Stopwatch()..start();
    var cancelled = false;
    try {
      await _syncAll(() => cancelled).timeout(_timeout);
      developer.log(
        '[로그아웃 전 동기화] result=SUCCESS duration=${stopwatch.elapsedMilliseconds}',
      );
    } on TimeoutException {
      cancelled = true;
      developer.log(
        '[로그아웃 전 동기화] result=FAIL reason=timeout '
        'duration=${stopwatch.elapsedMilliseconds}',
      );
    } catch (_) {
      cancelled = true;
      developer.log(
        '[로그아웃 전 동기화] result=FAIL reason=sync_error '
        'duration=${stopwatch.elapsedMilliseconds}',
      );
    }
  }

  /// 앞 단계가 오류로 끝나거나 [isCancelled]가 되면 뒤 단계를 시작하지 않는다.
  /// 단계 오류는 컨트롤러 상태에만 남고 예외로 나오지 않으므로 호출부가 결과를
  /// 알 수 있게 실패를 예외로 바꿔 던진다.
  Future<void> _syncAll(bool Function() isCancelled) async {
    final steps = <(String, Future<void> Function(), bool Function())>[
      (
        'bookshelf',
        () => ref
            .read(bookshelfSyncControllerProvider.notifier)
            .syncNow(userInitiated: true),
        () => ref.read(bookshelfSyncControllerProvider).hasError,
      ),
      (
        'note',
        () => ref
            .read(bookNoteSyncControllerProvider.notifier)
            .syncNow(userInitiated: true),
        () => ref.read(bookNoteSyncControllerProvider).hasError,
      ),
      (
        'reflection',
        () => ref
            .read(bookReflectionSyncControllerProvider.notifier)
            .syncNow(userInitiated: true),
        () => ref.read(bookReflectionSyncControllerProvider).hasError,
      ),
      (
        'tag',
        () => ref.read(tagSyncControllerProvider.notifier).syncNow(),
        () => ref.read(tagSyncControllerProvider).hasError,
      ),
    ];
    for (final (name, run, failed) in steps) {
      if (isCancelled()) return;
      await run();
      if (failed()) throw StateError('sync step failed: $name');
    }
  }
}
