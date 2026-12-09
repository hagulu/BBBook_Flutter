import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'app_section.dart';
import 'book_thumbnail_frame.dart';

/// 공통 Skeleton Screen.
///
/// 콘텐츠를 불러오는 동안 스피너 대신 "실제 화면과 같은 모양"의 회색 조각을
/// 보여줘, 데이터가 도착했을 때 레이아웃이 튀지 않게 한다.
///
/// 구성
/// - [AppSkeleton]: shimmer 애니메이션을 구동하는 호스트. 화면(또는 영역) 하나에
///   하나만 둔다. 아래 조각들이 모두 같은 호스트 기준 좌표로 빛이 쓸고 지나가
///   한 덩어리처럼 움직인다.
/// - [AppSkeletonBody]: 화면 본문을 통째로 채우는 호스트 + 스크롤 없는 뷰포트.
/// - 조각: [AppSkeletonBox], [AppSkeletonLine], [AppSkeletonCircle], [AppSkeletonBookCover]
/// - 조합: [AppSkeletonCard], [AppSkeletonParagraph]
/// - 목록 프리셋: [AppSkeletonTextRows], [AppSkeletonCardRows],
///   [AppSkeletonBookRows], [AppSkeletonGrid]
///
/// 조각과 프리셋은 반드시 [AppSkeleton]/[AppSkeletonBody] 아래에서 쓴다(없으면
/// 애니메이션 없이 정적으로 그려진다). 카드 테두리·배경 같은 틀은 shimmer를
/// 받지 않고 조각만 받는다.
///
/// 시스템의 "동작 줄이기"가 켜져 있으면 애니메이션 없이 정적으로 표시한다.
class AppSkeleton extends StatefulWidget {
  const AppSkeleton({super.key, required this.child});

  final Widget child;

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  static const _period = Duration(milliseconds: 1400);

  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
  );
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = !MediaQuery.disableAnimationsOf(context);
    if (shouldAnimate == _animating) return;
    _animating = shouldAnimate;
    if (shouldAnimate) {
      // 빛줄기가 왼쪽 밖에서 시작해 오른쪽 밖으로 빠져나가는 범위.
      _controller.repeat(min: -0.5, max: 1.5, period: _period);
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: '로딩 중',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: _SkeletonScope(
            animating: _animating,
            animation: _controller,
            hostContext: context,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _SkeletonScope extends InheritedWidget {
  const _SkeletonScope({
    required this.animating,
    required this.animation,
    required this.hostContext,
    required super.child,
  });

  final bool animating;
  final Animation<double> animation;
  final BuildContext hostContext;

  @override
  bool updateShouldNotify(_SkeletonScope oldWidget) =>
      animating != oldWidget.animating;
}

/// 화면 본문을 채우는 Skeleton 영역.
///
/// [AppSkeleton] 호스트와, 내용이 영역보다 길어도 넘침 오류 없이 잘라내는
/// 스크롤 불가 뷰포트를 함께 제공한다.
class AppSkeletonBody extends StatelessWidget {
  const AppSkeletonBody({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.refreshable = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// true면 내용이 짧아도 당겨서 새로고침([RefreshIndicator])이 로딩 중에도
  /// 동작하도록 스크롤 가능 상태로 둔다. 책장 탭처럼 바깥 `RefreshIndicator`가
  /// 이 영역의 스크롤을 감지해야 할 때만 켠다.
  final bool refreshable;

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      child: SingleChildScrollView(
        physics: refreshable
            ? const AlwaysScrollableScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        padding: padding,
        child: child,
      ),
    );
  }
}

/// shimmer에 쓰는 두 색. 기존 색상 토큰만 조합한다 — 밝은 모드는 [border]
/// 바탕에 옅은 [surfaceSubtle] 빛, 다크 모드는 반대로 어두운 바탕에 밝은 빛.
class _SkeletonColors {
  const _SkeletonColors({required this.base, required this.highlight});

  final Color base;
  final Color highlight;

  factory _SkeletonColors.of(BuildContext context) {
    final palette = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? _SkeletonColors(
            base: palette.surfaceSubtle,
            highlight: palette.border,
          )
        : _SkeletonColors(
            base: palette.border,
            highlight: palette.surfaceSubtle,
          );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform(this.slidePercent);

  final double slidePercent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0, 0);
  }
}

/// 조각 하나에 호스트 기준 shimmer를 입힌다.
class _SkeletonShimmer extends StatelessWidget {
  const _SkeletonShimmer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SkeletonScope>();
    if (scope == null || !scope.animating) return child;

    final colors = _SkeletonColors.of(context);
    return AnimatedBuilder(
      animation: scope.animation,
      child: child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) =>
            _createShader(context, scope, colors, bounds),
        child: child,
      ),
    );
  }

  static Shader _createShader(
    BuildContext context,
    _SkeletonScope scope,
    _SkeletonColors colors,
    Rect bounds,
  ) {
    // 조각의 로컬 좌표계에서 "호스트 전체"를 덮는 사각형을 기준으로 그라디언트를
    // 만들면 모든 조각이 같은 빛줄기를 공유한다.
    var rect = bounds;
    final hostBox = scope.hostContext.findRenderObject();
    final boneBox = context.findRenderObject();
    if (hostBox is RenderBox &&
        hostBox.hasSize &&
        boneBox is RenderBox &&
        boneBox.attached &&
        boneBox.hasSize) {
      final offset = boneBox.localToGlobal(Offset.zero, ancestor: hostBox);
      rect = Rect.fromLTWH(
        -offset.dx,
        -offset.dy,
        hostBox.size.width,
        hostBox.size.height,
      );
    }
    return LinearGradient(
      begin: const Alignment(-1, -0.3),
      end: const Alignment(1, 0.3),
      colors: [colors.base, colors.highlight, colors.base],
      stops: const [0.1, 0.3, 0.5],
      transform: _SlidingGradientTransform(scope.animation.value),
    ).createShader(rect);
  }
}

/// 둥근 사각형 조각. [width]를 생략하면 가용 너비를 모두 쓴다(가로
/// [Row] 안에서는 [Expanded]로 감싸거나 [width]를 지정할 것).
class AppSkeletonBox extends StatelessWidget {
  const AppSkeletonBox({super.key, this.width, this.height, this.radius = 8});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return _SkeletonShimmer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _SkeletonColors.of(context).base,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: SizedBox(width: width ?? double.infinity, height: height),
      ),
    );
  }
}

/// 글 한 줄을 흉내 내는 조각. 너비는 [width](고정) 또는 [widthFactor](부모
/// 너비 대비 비율) 중 하나로 정하고, 둘 다 없으면 가용 너비를 모두 쓴다.
class AppSkeletonLine extends StatelessWidget {
  const AppSkeletonLine({
    super.key,
    this.width,
    this.widthFactor,
    this.height = 12,
  }) : assert(width == null || widthFactor == null);

  final double? width;
  final double? widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final line = AppSkeletonBox(
      width: width,
      height: height,
      radius: height / 2 < 6 ? height / 2 : 6,
    );
    if (widthFactor == null) return line;
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: line,
    );
  }
}

/// 원형 조각(아바타 등).
class AppSkeletonCircle extends StatelessWidget {
  const AppSkeletonCircle({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return _SkeletonShimmer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _SkeletonColors.of(context).base,
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(dimension: size),
      ),
    );
  }
}

/// 실제 카드와 같은 틀(표면색 + 둥근 모서리 + 테두리 또는 부드러운 그림자)을
/// 가진 Skeleton 카드. 틀은 shimmer를 받지 않고 안쪽 조각만 반짝인다.
///
/// [elevated]가 true면 테두리 대신 [AppPalette.shadowSoft] 그림자를 쓴다 —
/// 책장 카드·책 기록 섹션 카드처럼 그림자 규격을 쓰는 화면용.
class AppSkeletonCard extends StatelessWidget {
  const AppSkeletonCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: elevated ? null : Border.all(color: colors.border),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: colors.shadowSoft,
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// 여러 줄 본문 문단. 마지막 줄만 [lastLineFactor] 비율로 짧게 그린다.
class AppSkeletonParagraph extends StatelessWidget {
  const AppSkeletonParagraph({
    super.key,
    this.lines = 4,
    this.lineHeight = 13,
    this.spacing = 8,
    this.lastLineFactor = 0.6,
  });

  final int lines;
  final double lineHeight;
  final double spacing;
  final double lastLineFactor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < lines; i++) ...[
          if (i > 0) SizedBox(height: spacing),
          AppSkeletonLine(
            height: lineHeight,
            widthFactor: i == lines - 1 ? lastLineFactor : null,
          ),
        ],
      ],
    );
  }
}

/// 구분선으로 나뉜 글 목록(제목·본문 미리보기·메타). 커뮤니티 글 목록
/// (`CommunityContentCard` + `CommunityContentDivider`)과 같은 규격이다.
class AppSkeletonTextRows extends StatelessWidget {
  const AppSkeletonTextRows({super.key, this.count = 1});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              indent: 12,
              endIndent: 12,
              color: AppColors.of(context).border,
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.6, height: 16),
                SizedBox(height: 10),
                AppSkeletonLine(height: 13),
                SizedBox(height: 6),
                AppSkeletonLine(widthFactor: 0.8, height: 13),
                SizedBox(height: 14),
                AppSkeletonLine(widthFactor: 0.25, height: 11),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 테두리 카드 목록(제목 + 메타 한 줄).
///
/// [joined]가 true면 공지사항 목록처럼 카드 하나 안에 행을 이어 붙이고,
/// false면 노트 목록처럼 카드를 따로 띄운다.
class AppSkeletonCardRows extends StatelessWidget {
  const AppSkeletonCardRows({super.key, this.count = 1, this.joined = false});

  final int count;
  final bool joined;

  @override
  Widget build(BuildContext context) {
    if (joined) {
      return AppSkeletonCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0)
                Divider(height: 1, color: AppColors.of(context).border),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSkeletonLine(widthFactor: 0.55, height: 15),
                    SizedBox(height: 8),
                    AppSkeletonLine(widthFactor: 0.25, height: 12),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          const AppSkeletonCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.45, height: 14),
                SizedBox(height: 9),
                AppSkeletonLine(widthFactor: 0.3, height: 11),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 책 표지의 로딩 상태. 실제 썸네일과 같은 틀 안에서 빛이 움직인다.
class AppSkeletonBookCover extends StatelessWidget {
  const AppSkeletonBookCover({super.key, this.width});

  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: BookThumbnailFrame(
        child: _SkeletonShimmer(
          child: ColoredBox(color: _SkeletonColors.of(context).base),
        ),
      ),
    );
  }
}

/// 책 표지 썸네일 + 글줄 목록. 기본은 카드 규격이고, [AppSkeletonBookRows.flat]은
/// 카드 없이 옅은 구분선으로 나눈 책 검색 결과 행(`SearchResultRow`)과 같은 규격이다.
class AppSkeletonBookRows extends StatelessWidget {
  const AppSkeletonBookRows({super.key, this.count = 1, this.coverWidth = 56})
    : flat = false;

  /// 카드 없는 행 규격(행 위아래 16, 표지와 글 사이 16, 행 사이 구분선).
  const AppSkeletonBookRows.flat({
    super.key,
    this.count = 3,
    this.coverWidth = 64,
  }) : flat = true;

  final int count;
  final double coverWidth;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSkeletonBookCover(width: coverWidth),
        SizedBox(width: flat ? 16 : 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSkeletonLine(height: 15),
              SizedBox(height: 6),
              AppSkeletonLine(widthFactor: 0.6, height: 15),
              SizedBox(height: 10),
              AppSkeletonLine(widthFactor: 0.4, height: 12),
              SizedBox(height: 6),
              AppSkeletonLine(widthFactor: 0.3, height: 11),
            ],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (flat) ...[
            if (i > 0) const AppRowDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: row,
            ),
          ] else ...[
            if (i > 0) const SizedBox(height: 10),
            AppSkeletonCard(padding: const EdgeInsets.all(12), child: row),
          ],
        ],
      ],
    );
  }
}

/// 책 표지 그리드(표지 2:3 + 제목 + 저자). 책장 그리드와 같은 열·간격·비율을
/// 기본값으로 쓴다.
class AppSkeletonGrid extends StatelessWidget {
  const AppSkeletonGrid({
    super.key,
    this.count,
    this.crossAxisCount = 3,
    this.childAspectRatio = 0.46,
    this.crossAxisSpacing = 12,
    this.mainAxisSpacing = 16,
    this.coverWidthFactor = 1,
  });

  /// 칸 수. 생략하면 한 줄([crossAxisCount]칸)만 그린다.
  final int? count;
  final int crossAxisCount;
  final double childAspectRatio;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final double coverWidthFactor;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: crossAxisSpacing,
        mainAxisSpacing: mainAxisSpacing,
        childAspectRatio: childAspectRatio,
      ),
      itemCount: count ?? crossAxisCount,
      itemBuilder: (context, index) =>
          _SkeletonGridCell(coverWidthFactor: coverWidthFactor),
    );
  }
}

class _SkeletonGridCell extends StatelessWidget {
  const _SkeletonGridCell({required this.coverWidthFactor});

  final double coverWidthFactor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FractionallySizedBox(
          widthFactor: coverWidthFactor,
          alignment: AlignmentDirectional.centerStart,
          child: const AppSkeletonBookCover(),
        ),
        const SizedBox(height: 6),
        const AppSkeletonLine(widthFactor: 0.9, height: 12),
        const SizedBox(height: 4),
        const AppSkeletonLine(widthFactor: 0.55, height: 11),
      ],
    );
  }
}
