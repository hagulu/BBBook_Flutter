import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';

const _kLabels = ['읽을 책', '읽는 중', '완독', '읽기 중단'];

// 둥근 사각형(알약 아님). 하단 내비게이션이 전체가 둥근 알약(반경 999)이라,
// 상단은 높이의 절반(22)보다 작은 반경으로 모양이 겹치지 않게 한다. 선택
// 칸은 트랙 안쪽으로 _kThumbInset만큼 들여 그려, 트랙과 모서리 곡률이 맞는다.
const _kTrackRadius = 20.0;
const _kThumbInset = 2.0;
const _kThumbRadius = _kTrackRadius - _kThumbInset;
const _kTrackMinHeight = 44.0;
const _kLabelHorizontalPadding = 2.0;
const _kLabelVerticalPadding = 4.0;
const _kSearchGap = 8.0;

// surfaceSubtle(0) ↔ accentSurface(1) 사이의 트랙 농도.
const _kTrackTintMix = 0.5;

// 칸이 균등 분할이라 선택 여부로 굵기가 달라도 선택 칸 크기는 흔들리지 않는다.
const _kSelectedLabelStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w700,
  letterSpacing: 0,
  height: 1.2,
);
const _kUnselectedLabelStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
  height: 1.2,
);

/// 책장 상단의 상태 탭 바(읽을 책/읽는 중/완독/[읽기 중단]).
///
/// iOS segmented control처럼 옅은 트랙 위에서 흰색 선택 칸이 미끄러지는 탭
/// 바다(칸 사이 구분선은 두지 않는다). 칸은 트랙 폭을 탭 개수로 균등 분할하고,
/// 선택 칸은 [controller]의 진행률을 따라 이동하므로 본문 스와이프와도
/// 자연스럽게 연결된다. 선택·탭 전환은 [controller]가 전담하고, 이 위젯은
/// 모양만 그린다. 트랙 오른쪽에는 간격을 두고 분리된 검색 버튼이 놓인다.
///
/// 읽기 중단 탭이 노출되거나 사라질 때는 칸 폭이 3등분 ↔ 4등분으로 다시
/// 나뉜다.
class BookshelfTabBar extends StatelessWidget {
  const BookshelfTabBar({
    super.key,
    required this.controller,
    required this.hasStoppedTab,
    this.onSearchPressed,
  });

  final TabController controller;

  /// 읽기 중단 탭 노출 여부. [controller]의 length(4 또는 3)와 일치해야 한다.
  final bool hasStoppedTab;

  /// 검색 버튼 콜백. 검색 기능을 연결하기 전에는 null이며, 이때 버튼은
  /// 눌러도 동작하지 않는다.
  final VoidCallback? onSearchPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final count = hasStoppedTab ? _kLabels.length : _kLabels.length - 1;
    assert(controller.length == count);

    // 트랙 색: accentSurface는 진하고 surfaceSubtle은 너무 옅어, 두 토큰을
    // 절반씩 섞은 중간 농도를 쓴다(다크는 두 토큰이 거의 같아 차이가 없다).
    final trackColor = Color.lerp(
      colors.surfaceSubtle,
      colors.accentSurface,
      _kTrackTintMix,
    )!;

    // 선택 칸 색: 라이트는 흰색(surface), 다크는 트랙보다 한 단계 밝은 중성
    // 회색(border)이라야 칸이 트랙 위에서 구분된다.
    final thumbColor = dark ? colors.border : colors.surface;

    final track = DecoratedBox(
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(_kTrackRadius),
      ),
      child: TabBar(
        controller: controller,
        isScrollable: false,
        tabAlignment: TabAlignment.fill,
        dividerHeight: 0,
        padding: EdgeInsets.zero,
        labelPadding: EdgeInsets.zero,
        labelStyle: _kSelectedLabelStyle,
        unselectedLabelStyle: _kUnselectedLabelStyle,
        labelColor: colors.textStrong,
        unselectedLabelColor: colors.textMuted,
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorAnimation: TabIndicatorAnimation.linear,
        indicatorWeight: 0,
        indicatorPadding: const EdgeInsets.all(_kThumbInset),
        indicator: BoxDecoration(
          color: thumbColor,
          borderRadius: BorderRadius.circular(_kThumbRadius),
          boxShadow: [
            BoxShadow(
              color: colors.shadowSoft,
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
            BoxShadow(
              color: colors.shadowSoft,
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        // 선택 칸이 이동하는 것이 곧 피드백이라 리플·상태 레이어는 끈다.
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
        tabs: [
          for (final label in _kLabels.take(count)) _BookshelfTabLabel(label),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(child: track),
          const SizedBox(width: _kSearchGap),
          _SearchButton(
            color: trackColor,
            iconColor: colors.accentForeground,
            onPressed: onSearchPressed,
          ),
        ],
      ),
    );
  }
}

/// 탭 트랙과 떨어져 오른쪽에 놓이는 검색 버튼. 트랙과 같은 배경·모서리라
/// 한 쌍의 컨트롤로 읽히되, 간격으로 분리해 탭이 아님을 드러낸다.
class _SearchButton extends StatelessWidget {
  const _SearchButton({
    required this.color,
    required this.iconColor,
    required this.onPressed,
  });

  final Color color;
  final Color iconColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(_kTrackRadius),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        constraints: const BoxConstraints(
          minWidth: _kTrackMinHeight,
          minHeight: _kTrackMinHeight,
        ),
        padding: EdgeInsets.zero,
        tooltip: '검색',
        icon: Icon(
          PhosphorIconsRegular.magnifyingGlass,
          color: iconColor,
          size: 20,
        ),
        onPressed: onPressed,
      ),
    );
  }
}

class _BookshelfTabLabel extends StatelessWidget {
  const _BookshelfTabLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    // 글자 크기를 키운 환경에서 라벨이 한 줄에 안 들어가면 줄바꿈되고 트랙이
    // 함께 높아진다(고정 높이 대신 최소 높이만 보장).
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _kTrackMinHeight),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _kLabelHorizontalPadding,
            vertical: _kLabelVerticalPadding,
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
