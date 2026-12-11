import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/main_shell_tab_provider.dart';
import '../../../app/router.dart';
import '../../auth/providers/auth_notifier.dart';
import '../../book_record/models/book_record_launch_request.dart';
import '../../book_record/screens/book_record_screen.dart';
import '../../record_sync/providers/record_sync_providers.dart';
import '../data/home_widget_platform.dart';
import '../models/home_widget_launch.dart';
import '../providers/home_widget_providers.dart';
import '../screens/home_widget_settings_screen.dart';
import '../../../shared/widgets/app_snackbar.dart';
import 'home_widget_route_tracker.dart';

/// 앱 루트에서 홈 화면 위젯을 돌본다.
///
/// - 위젯 내용 발행기([homeWidgetPublisherProvider])를 앱이 떠 있는 동안 살려 둔다.
/// - 위젯을 눌러 앱이 열리면, 앱을 쓸 수 있고 메인 화면(`/feed`)이 뜬 뒤에 해당
///   화면으로 보낸다. 기록 기능은 위젯에서 처리하지 않고 기존 책 기록 상세의 쪽수
///   입력·메모 작성·완독 처리로 연결한다.
class HomeWidgetCoordinator extends ConsumerStatefulWidget {
  const HomeWidgetCoordinator({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  ConsumerState<HomeWidgetCoordinator> createState() =>
      _HomeWidgetCoordinatorState();
}

class _HomeWidgetCoordinatorState extends ConsumerState<HomeWidgetCoordinator> {
  final _platform = HomeWidgetPlatform.instance;
  final _pending = Queue<HomeWidgetLaunch>();
  StreamSubscription<void>? _subscription;
  Listenable? _routerListenable;
  bool _openScheduled = false;

  @override
  void initState() {
    super.initState();
    _subscription = _platform.launchAvailable.listen((_) => _takeLaunches());
    unawaited(_takeLaunches());
    final router = ref.read(goRouterProvider);
    _routerListenable = router.routerDelegate..addListener(_openNextWhenReady);
  }

  Future<void> _takeLaunches() async {
    try {
      while (mounted) {
        final launch = HomeWidgetLaunch.parse(await _platform.takeLaunch());
        if (launch == null) break;
        // 연달아 눌러도 마지막 진입만 따른다.
        _pending
          ..clear()
          ..add(launch);
      }
    } on MissingPluginException {
      // 위젯을 지원하지 않는 플랫폼(테스트 환경 포함).
    } catch (_) {
      developer.log('[홈 위젯 진입] result=FAIL reason=take_launch_error');
    }
    _openNextWhenReady();
  }

  /// 앱을 쓸 수 있고 메인 화면이 뜬 뒤에만 연다. 온보딩·인증 확인 중에 화면을
  /// 쌓으면 라우터가 메인으로 바뀌며 함께 사라지고, 최초 기록 받기가 끝나기 전에
  /// 열면 책을 아직 찾을 수 없다.
  bool get _ready {
    final auth = ref.read(authNotifierProvider);
    if (!auth.canUseApp) return false;
    final location = ref
        .read(goRouterProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    if (location != '/feed' || widget.navigatorKey.currentState == null) {
      return false;
    }
    return _initialSyncDone(auth.isStandalone, auth.user?.id);
  }

  /// `InitialRecordSyncGate`가 메인 화면을 보여주는 조건과 같다. `/feed`에서는
  /// 게이트가 이 컨트롤러를 이미 구독하고 있어 읽기만으로 새로 만들지 않는다.
  bool _initialSyncDone(bool isStandalone, int? userId) {
    if (isStandalone) return true;
    if (userId == null) return false;
    return ref.read(initialRecordSyncControllerProvider(userId)).phase ==
        InitialRecordSyncPhase.completed;
  }

  void _openNextWhenReady() {
    if (!mounted || _pending.isEmpty || _openScheduled || !_ready) return;
    // 라우터가 `/feed`를 알린 직후에는 Navigator에 이전 페이지(온보딩 등)가 아직
    // 남아 있을 수 있다. 그 위에 쌓은 화면은 페이지가 교체될 때 함께 사라지므로,
    // 메인 화면이 실제로 그려진 뒤(두 프레임 뒤) 다시 확인하고 연다.
    _openScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openScheduled = false;
        if (!mounted || _pending.isEmpty || !_ready) return;
        _open(_pending.removeFirst());
      });
      WidgetsBinding.instance.scheduleFrame();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _open(HomeWidgetLaunch launch) {
    // 위젯이 다른 계정의 책을 그리던 때의 진입이면 책 id가 지금 계정의 다른 책을
    // 가리킬 수 있어 열지 않는다(앱만 연 상태로 둔다).
    final owner = ref.read(authNotifierProvider).recordOwnerId;
    if (launch.action.targetsBook && launch.owner != '$owner') {
      developer.log('[홈 위젯 진입] result=SKIP reason=owner_mismatch');
      return;
    }
    final navigator = widget.navigatorKey.currentState!;
    switch (launch.action) {
      case HomeWidgetLaunchAction.app:
        break;
      case HomeWidgetLaunchAction.settings:
        if (!_closeScreensAbove(navigator)) return;
        unawaited(
          navigator.push<void>(
            _entryRoute((_) => const HomeWidgetSettingsScreen()),
          ),
        );
      case HomeWidgetLaunchAction.library:
        if (!_closeScreensAbove(navigator)) return;
        ref.read(mainShellTabIndexProvider.notifier).state = 0;
      case HomeWidgetLaunchAction.detail:
      case HomeWidgetLaunchAction.page:
      case HomeWidgetLaunchAction.memo:
      case HomeWidgetLaunchAction.finish:
        final request = switch (launch.action) {
          HomeWidgetLaunchAction.page => BookRecordLaunchRequest(
            BookRecordLaunchAction.pageInput,
          ),
          HomeWidgetLaunchAction.memo => BookRecordLaunchRequest(
            BookRecordLaunchAction.memo,
          ),
          HomeWidgetLaunchAction.finish => BookRecordLaunchRequest(
            BookRecordLaunchAction.finish,
          ),
          _ => null,
        };
        if (!_closeScreensAbove(navigator)) return;
        unawaited(
          navigator.push<void>(
            _entryRoute(
              (_) => BookRecordScreen(
                userBookId: launch.userBookId!,
                launchRequest: request,
              ),
            ),
          ),
        );
    }
  }

  /// 위젯으로 새 화면을 열기 전에, 메인 화면 위에 쌓인 화면(이전 위젯 진입으로 연
  /// 책 기록·노트 등)을 정리한다 — 위젯을 누를 때마다 화면이 겹겹이 쌓이지 않고
  /// "메인 → 연 화면" 한 단계로 유지한다. 닫는 애니메이션 없이 바로 걷어 내고 새
  /// 화면 하나만 열리게 한다.
  ///
  /// 시트·다이얼로그가 떠 있거나 닫기 전에 확인이 필요한 화면(`PopScope`, 작성·생성
  /// 중)이 하나라도 있으면 아무것도 걷어 내지 않고 false를 돌려준다 — 작성 중인
  /// 내용을 버리지 않고, 걷어 낸 편집 화면이 뒤늦게 결과를 돌려주며 새로 연 화면을
  /// 닫아 버리는 일도 막는다. 이때는 위젯 진입을 열지 않고 하던 화면을 그대로 둔다.
  bool _closeScreensAbove(NavigatorState navigator) {
    final above = homeWidgetRouteTracker.routes
        .where((route) => route.navigator == navigator && !route.isFirst)
        .toList();
    final busy = above.any(
      (route) =>
          route is PopupRoute ||
          route.popDisposition != RoutePopDisposition.pop,
    );
    if (busy) {
      developer.log('[홈 위젯 진입] result=SKIP reason=editing');
      AppSnackBar.info(navigator.context, '작성 중인 화면이 있어 그대로 두었어요');
      return false;
    }
    for (final route in above.reversed) {
      if (!route.isActive) continue;
      if (route.settings is Page) {
        // 라우터가 관리하는 페이지는 라우터를 거쳐 닫는다(이때는 맨 위에 있다).
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }
    return true;
  }

  /// 위젯 진입 화면은 전환 애니메이션 없이 바로 띄운다(앱이 열리는 전환과 겹쳐
  /// 정신없지 않게). 뒤로 갈 때도 바로 닫힌다.
  Route<void> _entryRoute(WidgetBuilder builder) => PageRouteBuilder<void>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => builder(context),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(homeWidgetPublisherProvider);
    ref.listen(authNotifierProvider, (_, _) => _openNextWhenReady());
    final userId = ref.watch(
      authNotifierProvider.select((auth) => auth.user?.id),
    );
    if (userId != null) {
      // 최초 기록 받기가 끝나면 기다리던 위젯 진입을 연다.
      ref.listen(
        initialRecordSyncControllerProvider(userId).select((s) => s.phase),
        (_, _) => _openNextWhenReady(),
      );
    }
    return widget.child;
  }

  @override
  void dispose() {
    _routerListenable?.removeListener(_openNextWhenReady);
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
