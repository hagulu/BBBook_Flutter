import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 독서 리포트의 숫자·차트가 화면에 처음 들어왔을 때 한 번만 등장 애니메이션을
/// 시작하게 해 준다. 아래쪽 차트는 진입 즉시 재생하면 보이기 전에 끝나 버리므로
/// 스크롤로 화면 안에 들어오는 순간을 기다린다.
///
/// 스크롤 뷰를 [ReadingStatsRevealScope]로 감싸면 스크롤뿐 아니라 내용
/// 높이가 바뀌어(태그 접기 등) 아래 차트가 스크롤 없이 화면에 들어온 경우도
/// 알아챈다. 범위가 없으면 가장 가까운 스크롤 위치 변화만 지켜본다.
///
/// [builder]는 아직 안 보였으면 `revealed: false`(애니메이션 시작 전 모양),
/// 보인 뒤에는 `true`로 다시 그린다. 직접 컨트롤러를 돌리는 위젯은
/// [onReveal]에서 시작한다. 시스템의 "애니메이션 줄이기"가 켜져 있으면 바로
/// 드러낸다.
class ReadingStatsReveal extends StatefulWidget {
  const ReadingStatsReveal({super.key, required this.builder, this.onReveal});

  final Widget Function(BuildContext context, bool revealed) builder;
  final VoidCallback? onReveal;

  @override
  State<ReadingStatsReveal> createState() => _ReadingStatsReveal();
}

class _ReadingStatsReveal extends State<ReadingStatsReveal> {
  bool _revealed = false;
  Listenable? _source;
  bool _checkScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revealed) return;

    if (MediaQuery.disableAnimationsOf(context)) {
      _revealed = true;
      _detach();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReveal?.call();
      });
      return;
    }

    final Listenable? source =
        context.getInheritedWidgetOfExactType<_RevealScopeData>()?.changes ??
        Scrollable.maybeOf(context)?.position;
    if (source != _source) {
      _detach();
      _source = source?..addListener(_onChanged);
    }
    _scheduleCheck();
  }

  /// 스크롤 알림은 새 위치로 레이아웃되기 전에 올 수 있어, 바로 한 번 보고
  /// 그 프레임이 그려진 뒤에도 한 번 더 본다.
  void _onChanged() {
    _check();
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_checkScheduled || _revealed) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      _check();
    });
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    _source?.removeListener(_onChanged);
    _source = null;
  }

  void _check() {
    if (_revealed || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;

    // 위젯 윗부분이 화면 아래 끝에서 조금(최대 80px) 올라왔을 때 시작한다.
    final top = box.localToGlobal(Offset.zero).dy;
    final threshold = math.min(box.size.height * .3, 80.0);
    if (top + threshold > MediaQuery.sizeOf(context).height) return;

    _detach();
    setState(() => _revealed = true);
    widget.onReveal?.call();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _revealed);
}

/// 독서 리포트 스크롤 뷰를 감싸, 스크롤과 스크롤 범위 변화(내용 높이가 바뀌어
/// 위치 보정만 일어난 경우 포함)를 아래 [ReadingStatsReveal]들에게 알린다.
class ReadingStatsRevealScope extends StatefulWidget {
  const ReadingStatsRevealScope({super.key, required this.child});

  final Widget child;

  @override
  State<ReadingStatsRevealScope> createState() =>
      _ReadingStatsRevealScopeState();
}

class _ReadingStatsRevealScopeState extends State<ReadingStatsRevealScope> {
  final _changes = _RevealChanges();

  @override
  void dispose() {
    _changes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<Notification>(
      onNotification: (notification) {
        if (notification is ScrollNotification ||
            notification is ScrollMetricsNotification) {
          _changes.ping();
        }
        return false;
      },
      child: _RevealScopeData(changes: _changes, child: widget.child),
    );
  }
}

class _RevealChanges extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _RevealScopeData extends InheritedWidget {
  const _RevealScopeData({required this.changes, required super.child});

  final _RevealChanges changes;

  @override
  bool updateShouldNotify(_RevealScopeData oldWidget) =>
      changes != oldWidget.changes;
}
