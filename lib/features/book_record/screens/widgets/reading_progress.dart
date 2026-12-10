import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../bookshelf/models/book_item.dart';
import '../../../bookshelf/models/record_patch.dart';
import '../../providers/book_record_providers.dart';
import '../../../../shared/widgets/keyboard_done_bar.dart';

/// 전체 페이지(또는 오디오북 진행률 상한)를 아는 책에서만 노출되는 진행률
/// 블록 — 노출 여부 자체는 호출부(`book_record_screen.dart`)가 결정한다.
///
/// 작은 퍼센트 라벨을 가는 진행 바 위에 얹어 한눈에 보여주고, 쪽수는 밑줄
/// 입력으로 고친다. 상태와 함께 탭 위 헤더에 놓여 어느 탭에서든 바로 고칠 수 있다. 진행 바는 표시 전용이며 드래그로 수정할 수 없다. 쪽수 입력은
/// 포커스를 얻으면 기존 값을 플레이스홀더로 보여주고 입력창은 비워, 지우지
/// 않고 바로 새 값을 입력할 수 있게 한다.
///
/// 직접 입력한 값은 키보드의 완료(제출) 액션을 눌렀을 때만 적용된다.
/// 입력 중 완료를 누르지 않고 포커스를 잃으면 마지막으로 적용된 값으로
/// 되돌린다.
class ReadingProgress extends ConsumerStatefulWidget {
  const ReadingProgress({
    super.key,
    required this.userBookId,
    required this.book,
    required this.leading,
    this.autofocusPageInput = false,
  });

  final int userBookId;
  final BookItem book;

  /// 윗줄에 놓이는 독서 상태. 상태와 진행률이 한 덩어리로 읽히도록(위: 상태,
  /// 아래: % 얹은 바 · 쪽수 입력) 같은 블록 안에서 배치한다.
  final Widget leading;

  /// 처음 그려질 때 쪽수 입력칸에 바로 포커스를 준다(홈 화면 위젯의 쪽수 기록 진입).
  final bool autofocusPageInput;

  @override
  ConsumerState<ReadingProgress> createState() => _ReadingProgressState();
}

class _ReadingProgressState extends ConsumerState<ReadingProgress>
    with WidgetsBindingObserver {
  late final _pageController = TextEditingController(
    text: '${widget.book.currentPage}',
  );
  final _pageFocus = FocusNode();
  late double _sliderValue = widget.book.currentPage.toDouble();
  // 마지막으로 실제 적용(저장 요청)된 값. widget.book.currentPage는 로컬
  // 저장이 반영되기 전까지 한 프레임 뒤처질 수 있어, 포커스 아웃 시
  // 되돌릴 기준값은 이 필드로 별도 관리한다.
  late int _committedPage = widget.book.currentPage;
  String? _pageHint;
  // 포커스를 얻은 뒤 키보드가 실제로 한 번이라도 올라왔는지 여부.
  // 포커스 직후 키보드가 올라오는 애니메이션 중에도 didChangeMetrics가
  // bottomInset==0인 상태로 먼저 호출될 수 있어, 키보드가 뜨기도 전에
  // "시스템 제스처로 닫혔다"고 오인해 바로 unfocus되는 것을 막는다.
  bool _keyboardShown = false;

  @override
  void initState() {
    super.initState();
    _pageFocus.addListener(_onFocusChanged);
    WidgetsBinding.instance.addObserver(this);
    if (widget.autofocusPageInput) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pageFocus.requestFocus();
      });
    }
  }

  /// 스크롤(→ [ScrollViewKeyboardDismissBehavior.onDrag])이 아니라 시스템
  /// 제스처 등으로 키보드가 내려가면 뷰 인셋이 0이 되는데, 그때도 입력
  /// 포커스(커서)를 그대로 두면 키보드 없이 편집 상태만 남는다 — 키보드가
  /// 실제로 올라온 뒤 다시 0이 되는 순간만 감지해 함께 풀어준다.
  @override
  void didChangeMetrics() {
    if (!mounted || !_pageFocus.hasFocus) return;
    final bottomInset = WidgetsBinding
        .instance
        .platformDispatcher
        .views
        .first
        .viewInsets
        .bottom;
    if (bottomInset > 0) {
      _keyboardShown = true;
      return;
    }
    if (_keyboardShown) _pageFocus.unfocus();
  }

  @override
  void didUpdateWidget(covariant ReadingProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.book.currentPage != oldWidget.book.currentPage &&
        !_pageFocus.hasFocus) {
      _committedPage = widget.book.currentPage;
      _pageController.text = '${widget.book.currentPage}';
      _sliderValue = widget.book.currentPage.toDouble();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageFocus.removeListener(_onFocusChanged);
    _pageController.dispose();
    _pageFocus.dispose();
    super.dispose();
  }

  /// 쪽수 입력칸 폭: 입력·힌트와 같은 글자로 잰 숫자 폭 + 여유 6dp(최소 40dp).
  double _pageInputWidth(BuildContext context) {
    final digits = math.max(3, '$_maxPage'.length);
    final painter = TextPainter(
      text: TextSpan(
        text: '9' * digits,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width + 6;
    painter.dispose();
    return math.max(40, width);
  }

  int get _maxPage =>
      widget.book.isAudioBook ? 100 : (widget.book.effectiveTotalPages ?? 0);

  void _onFocusChanged() {
    if (_pageFocus.hasFocus) {
      setState(() {
        _pageHint = _pageController.text;
        _pageController.clear();
      });
    } else {
      _keyboardShown = false;
      // 직접 입력 중 키보드 완료(제출)를 누르지 않고 포커스를 잃으면
      // 마지막으로 적용된 값으로 되돌린다.
      setState(() {
        _pageController.text = '$_committedPage';
        _sliderValue = _committedPage.toDouble();
      });
    }
  }

  int _clamp(int page) =>
      _maxPage > 0 ? page.clamp(0, _maxPage) : page.clamp(0, 1 << 31);

  void _apply(int page) {
    // widget.book.currentPage는 저장 요청이 반영되기 전까지 한 프레임
    // 이상 뒤처질 수 있어, 변경 여부는 그 값이 아니라 직전에 로컬로
    // 적용한 _committedPage와 비교한다. 그렇지 않으면 저장이 끝나기 전에
    // 연속으로 버튼을 눌러 원래 값으로 돌아왔을 때(예: 10 → 11 저장 중
    // → 다시 10) 두 번째 요청이 "변경 없음"으로 오인되어 저장 큐에서
    // 누락될 수 있다.
    final changed = page != _committedPage;
    _committedPage = page;
    setState(() {
      _pageController.text = '$page';
      _sliderValue = page.toDouble();
    });
    if (changed) _save(page);
  }

  void _commitPage() {
    final parsed = int.tryParse(_pageController.text.trim());
    _apply(parsed == null ? _committedPage : _clamp(parsed));
    _pageFocus.unfocus();
  }

  Future<void> _save(int page) {
    return ref
        .read(bookRecordControllerProvider(widget.userBookId).notifier)
        .updateRecord(RecordPatch(currentPage: page));
  }

  @override
  Widget build(BuildContext context) {
    final isAudioBook = widget.book.isAudioBook;
    // 오디오북은 currentPage 자체가 0~100 진행률 값이라 별도 총량 표시가
    // 없다 — 페이지 기반 총쪽수는 종이책/전자책에서만 의미가 있다.
    final totalPages = isAudioBook ? null : widget.book.effectiveTotalPages;
    // 진행률 바에 쓸 상한. 이 위젯은 호출부가 상한을 아는 책에서만 그려 항상
    // 값이 있다 — 오디오북은 100(%), 그 외는 총쪽수.
    final barMax = isAudioBook ? 100 : totalPages!;
    final colors = AppColors.of(context);
    final fraction = barMax > 0 ? (_sliderValue / barMax).clamp(0.0, 1.0) : 0.0;

    // 바 위에 얹는 작은 라벨. 퍼센트와 바가 같은 값(fraction)에서 나와 어긋나지
    // 않는다. 오디오북은 오른쪽 입력값 자체가 이미 퍼센트라 숫자를 또 보여주지
    // 않고 이름만 둔다.
    final label = Text(
      isAudioBook ? '진행률' : '${(fraction * 100).round()}%',
      style: TextStyle(
        fontSize: 13,
        fontWeight: isAudioBook ? FontWeight.w600 : FontWeight.w700,
        color: isAudioBook ? colors.textMuted : colors.progressFill,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    // 큰 글자·긴 총쪽수에서 입력칸과 "/ N쪽"이 한 줄에 다 들어가지 않으면 오른쪽
    // 글자가 다음 줄로 넘어가 가로로 넘치지 않는다.
    final entry = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        SizedBox(
          // 숫자 몇 자리만 들어가는 칸이라 밑줄이 길지 않게 폭을 줄인다. 입력·힌트와
          // 같은 글자로 가장 긴 쪽수(최소 세 자리)의 실제 폭을 재서 맞추므로, 글자
          // 배율이 커져도 숫자가 잘리지 않는다.
          width: _pageInputWidth(context),
          // 화면 읽기 프로그램이 이 숫자 칸이 무엇인지 알 수 있게 단위를 포함한
          // 이름을 준다(옆의 "/ 300쪽"·"%" 글자는 시각 보조라 따로 읽히지 않는다).
          child: Semantics(
            label: isAudioBook ? '진행률 퍼센트 입력' : '현재 쪽수 입력, 전체 $totalPages쪽',
            child: KeyboardDoneBar(
              // 포커스 해제만으로는 제출되지 않아 값이 되돌려지므로 먼저 적용한다.
              onDone: _commitPage,
              child: TextField(
                controller: _pageController,
                focusNode: _pageFocus,
                textAlign: TextAlign.end,
                keyboardType: TextInputType.number,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textStrong,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => _commitPage(),
                // 전역 입력창(필 배경)과 달리 밑줄만 둔다 — 숫자 한 칸을 고치는
                // 자리라 상자가 필요 없다.
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.border),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.border),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: colors.accentForeground,
                      width: 1.5,
                    ),
                  ),
                  hintText: _pageHint,
                  // 옅은 플레이스홀더 — 실제 입력값(textStrong)과 뚜렷이
                  // 구분되도록 textMuted보다 더 옅게 낮춘다.
                  hintStyle: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textMuted.withValues(alpha: 0.5),
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(
          isAudioBook ? '%' : '/ $totalPages쪽',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: colors.textMuted,
          ),
        ),
      ],
    );

    // 윗줄은 독서 상태(왼쪽), 아랫줄은 [작은 %] 위에 [바]를 쌓고 오른쪽에 쪽수
    // 입력이다. %는 바의 오른쪽 끝에 고정해 바 위에 얹고(바와 6dp 띄움), 오디오북의
    // "진행률" 이름은 예전처럼 왼쪽에 둔다. 바가 너무 짧아지는 좁은 화면·큰 글자
    // 배율에서는 바를 전체 폭으로 펴고 쪽수 입력만 그 아래 오른쪽 줄로 내린다.
    final bar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: isAudioBook ? Alignment.centerLeft : Alignment.centerRight,
          child: label,
        ),
        const SizedBox(height: 6),
        _ProgressLine(fraction: fraction),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final narrow = constraints.maxWidth < 300 || scale > 1.15;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: widget.leading),
            if (narrow) ...[
              bar,
              Align(alignment: Alignment.centerRight, child: entry),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: bar),
                  const SizedBox(width: 16),
                  entry,
                ],
              ),
          ],
        );
      },
    );
  }
}

/// 손잡이 없는 표시 전용 진행 바. 값이 바뀌면 부드럽게 늘어난다.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    // 화면 읽기 프로그램이 진행률 값을 읽을 수 있게 한다(예전 Slider가 하던 일).
    return Semantics(
      label: '독서 진행률',
      value: '${(fraction * 100).round()}%',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.border),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: fraction),
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: value.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(color: colors.progressFill),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
