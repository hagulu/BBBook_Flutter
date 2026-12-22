import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../bookshelf/screens/widgets/book_cover.dart';

/// 헤더 표지 폭. 배경으로 키워 쓰는 표지가 같은 이미지 캐시 항목을 재사용하도록
/// 두 곳이 같은 값을 쓴다.
const double bookBandCoverWidth = 84;

/// 번지는 표지 층을 보이는 영역보다 위아래로 더 크게 그리는 길이(dp). 블러·타일
/// 가장자리가 영역 밖으로 밀려나 보이지 않게 한다(넘친 부분은 잘려 나간다).
const double _backdropBlurBleed = 24;

/// 아래로 풀리는 마스크 영역을 보이는 영역보다 더 크게 잡는 길이(dp). 보이는 맨
/// 아래 줄이 마스크 가장자리의 반쯤 덮인 줄이 되지 않게, 픽셀 한두 줄보다 크기만
/// 하면 된다.
const double _backdropMaskOverrun = 8;

/// 배경으로 키운 표지의 블러 세기. 작을수록 표지의 윤곽·색 구분이 더 살아난다
/// (글자 대비 계산은 균일한 최악 색을 기준으로 해서 이 값과 무관하다).
const double _backdropBlurSigma = 22;

/// 배경으로 키운 표지에서 어느 부분을 보여 줄지(세로 기준: -1이 맨 위, 0이
/// 가운데, 1이 맨 아래). 표지는 세로로 길고 배경은 가로로 넓어 위아래가 잘리는데,
/// 표지의 중요한 그림·제목이 대체로 위쪽에 몰려 있어 위쪽을 더 보여 준다.
const Alignment _backdropCoverAlignment = Alignment(0, -0.6);

/// 헤더 배경이 아래쪽에서 페이지 배경으로 풀리는 구간의 길이(dp). 넓을수록
/// 경계가 부드럽고, 좁을수록 표지 색이 아래까지 진하게 남는다.
const double _backdropFadeLength = 120;

/// 책 표지·제목 뒤에 깔리는 가로 전체 배경. 카드처럼 모서리·그림자를 두지 않고,
/// 그 책의 표지를 크게 번지게(블러) 해서 책마다 다른 색이 자연스럽게 배어
/// 나오게 한다. 표지가 없거나 불러오지 못하면 옅은 브랜드 면 한 색이다.
///
/// 투명 앱바 뒤까지 같은 배경이 이어지도록, [extendUp]만큼 위로 더 그린다
/// (스크롤 헤더 안에서 위쪽 고정 여백 자리에 해당).
///
/// [below]는 헤더 아래에 이어지는 내용(상태·진행률)이다. 배경이 이것까지 함께
/// 덮고 그 맨 아래에서 풀려 끝난다. 배경을 영역 밖으로 삐져나가게 그리면, 스크롤
/// 조각(sliver) 경계를 가로지르는 부분이 스크롤 중 소수점 위치에서 얇은 색 줄로
/// 어긋나 보인다(완독 책에서 한줄평 바로 위에 생기던 줄).
class BookCoverBand extends StatelessWidget {
  const BookCoverBand({
    super.key,
    required this.child,
    this.below,
    this.imageUrl,
    this.title = '',
    this.extendUp = 0,
    this.topPadding = 12,
    this.fadeLength = _backdropFadeLength,
    this.fadeFraction,
    this.coverOpacity = 0.5,
  }) : assert(fadeFraction == null || (fadeFraction > 0 && fadeFraction <= 1));

  /// 번지게 할 표지. 없으면(로딩 중 포함) 옅은 브랜드 면 한 색이다.
  final String? imageUrl;
  final String title;
  final Widget child;
  final Widget? below;
  final double extendUp;
  final double topPadding;

  /// 배경이 아래쪽에서 페이지 배경으로 풀리는 구간의 길이(dp). 짧을수록 표지
  /// 색이 아래([below])까지 더 내려온다.
  final double fadeLength;

  /// 풀리는 구간을 배경 높이에 대한 비율(0~1]로 잡는다. 지정하면 [fadeLength]
  /// 대신 쓴다. [below] 내용이 상태마다 달라 배경 높이가 바뀌어도, 진하게 남는
  /// 구간과 풀리는 구간의 비율이 같아 어느 상태든 같은 느낌으로 흐려진다.
  final double? fadeFraction;

  /// 번진 표지의 진하기(0~1). 클수록 표지 색이 진하게 배어 나온다.
  final double coverOpacity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -extendUp,
          bottom: 0,
          child: _CoverBackdrop(
            imageUrl: imageUrl,
            title: title,
            fadeLength: fadeLength,
            fadeFraction: fadeFraction,
            coverOpacity: coverOpacity,
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, topPadding, 20, 22),
              child: child,
            ),
            ?below,
          ],
        ),
      ],
    );
  }
}

/// 표지를 헤더 폭으로 확대해 번지게 한 뒤, 페이지 배경색을 얹어 어떤 표지(흰색·
/// 검정 포함)에서도 글자 대비가 지켜지는 파스텔로 낮추고, 아래쪽은 마스크로
/// 서서히 투명하게 해 뒤의 페이지 배경과 이어 준다.
///
/// 비율은 최악 표지(검정·흰색·원색)를 놓고 토큰 글자색과의 대비를 계산해 정했다:
/// 표지 50% + 페이지 배경 오버레이(라이트 65%, 다크 50%)에서 제목 라이트
/// 8.5:1·다크 약 7:1, 저자·출판사(textBody) 라이트·다크 모두 5.3:1 이상.
/// 표지가 흰색이면 바탕이 옅은 브랜드 면으로 남아 영역 구분이 유지된다.
///
/// 표지는 헤더의 표지와 같은 [BookCover] 위젯(같은 폭 → 같은 이미지 캐시)을
/// 키워서 쓰므로 이미지를 따로 받지 않는다. 로딩·실패 때의 회색 면과 제목
/// 대체 그림은 확대되면 어색해 [BookCover.plain]으로 끄고, 블러는
/// [RepaintBoundary] 안에 둔다.
class _CoverBackdrop extends StatelessWidget {
  const _CoverBackdrop({
    required this.imageUrl,
    required this.title,
    required this.fadeLength,
    required this.fadeFraction,
    required this.coverOpacity,
  });

  final String? imageUrl;
  final String title;
  final double fadeLength;
  final double? fadeFraction;
  final double coverOpacity;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final url = imageUrl;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 표지 층은 보이는 영역보다 위아래로 _backdropBlurBleed씩 크게 그려 블러·타일
    // 가장자리가 영역 밖으로 밀려나게 하고, 아래로 풀리는 부분은 페이지색을 덮는
    // 대신 마스크로 투명하게 만든다.
    //
    // 마스크(dstIn)는 사각형 가장자리가 픽셀 경계에 걸리면, 걸친 한 줄에서 "원래 색 ×
    // (덮이지 않은 비율)"이 풀리지 않은 채 남는다. 마스크 영역이 보이는 영역과 같은
    // 크기면 맨 아래 한 줄에서 표지 색이 얇은 줄로 비치므로(헤더 아래 끝이 소수점
    // 위치라 가만히 있어도 보였고, 스크롤 위치에 따라 생겼다 사라졌다),
    // 마스크 영역을 보이는 영역보다 아래로 _backdropMaskOverrun 더 크게 잡고
    // ClipRect로 보이는 영역만 잘라 낸다. 보이는 맨 아래 줄은 항상 마스크에 완전히
    // 덮인 투명 구간이다.
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: -_backdropMaskOverrun,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) {
                    // 보이는 높이. 마스크는 이 지점에서 완전히 투명이 되고, 그 아래
                    // 여분 구간은 투명으로 이어진다.
                    final visible = bounds.height - _backdropMaskOverrun;
                    final fraction = fadeFraction;
                    final length = fraction != null
                        ? visible * fraction
                        : fadeLength;
                    final fade = length < visible ? length : visible;
                    // 직선 구간 몇 개로 풀면 시작·끝 경계가 띠처럼 보여, S자
                    // 곡선으로 여러 지점을 잡아 경계를 지운다. smoothstep보다 양 끝이
                    // 더 평평한 smootherstep을 써서 흐려지기 시작하는 곳과 끝나는
                    // 곳 모두 끊긴 느낌 없이 이어지게 한다.
                    const steps = 24;
                    final maskColors = <Color>[Colors.black];
                    final maskStops = <double>[0];
                    for (var i = 0; i <= steps; i++) {
                      final t = i / steps;
                      maskStops.add((visible - fade * (1 - t)) / bounds.height);
                      maskColors.add(
                        Colors.black.withValues(
                          alpha: 1 - t * t * t * (t * (t * 6 - 15) + 10),
                        ),
                      );
                    }
                    return LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: maskColors,
                      stops: maskStops,
                    ).createShader(bounds);
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: colors.accentSurface),
                      if (url != null && url.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: -_backdropBlurBleed,
                          bottom: -_backdropBlurBleed,
                          child: Opacity(
                            opacity: coverOpacity,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: _backdropBlurSigma,
                                sigmaY: _backdropBlurSigma,
                                tileMode: TileMode.mirror,
                              ),
                              child: FittedBox(
                                fit: BoxFit.cover,
                                alignment: _backdropCoverAlignment,
                                child: SizedBox(
                                  width: bookBandCoverWidth,
                                  child: BookCover(
                                    imageUrl: url,
                                    title: title,
                                    plain: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ColoredBox(
                        color: colors.pageBackground.withValues(
                          alpha: dark ? 0.5 : 0.65,
                        ),
                      ),
                    ],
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

/// [BookCoverBand] 위에 뜨는 투명 앱바. 뒤로가기와 [actions]만 두고(제목은 띠 안
/// 헤더에 있다), 본문이 그 뒤로 비쳐 보인다. 이 앱바를 쓰는 화면은
/// `extendBodyBehindAppBar`를 켜고 본문을 [bookBandTopInset]만큼 아래에서 시작한다.
class BookBandAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BookBandAppBar({super.key, this.actions});

  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final iconBrightness = dark ? Brightness.light : Brightness.dark;
    final topInset = bookBandTopInset(context);
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: colors.textStrong,
      elevation: 0,
      scrolledUnderElevation: 0,
      actions: actions,
      // 투명 앱바는 색 밝기를 어둡다고 읽어 흰 상태 표시줄 아이콘을 요청하므로,
      // 앱 전체 설정과 같은 값을 명시한다(옅은 헤더 배경 위에서도 보이게).
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: Theme.of(context).brightness,
        statusBarIconBrightness: iconBrightness,
        systemNavigationBarColor: colors.pageBackground,
        systemNavigationBarIconBrightness: iconBrightness,
      ),
      // 뒤에 지나가는 내용이 글자와 겹쳐 읽히지 않도록 살짝 흐리게 비춘다.
      // 오버레이는 옅게만 얹고 아래 12dp에서 풀어, 헤더 배경(표지 번짐)이 앱바
      // 뒤까지 이어질 때 앱바 아래 경계에 색 차이가 생기지 않게 한다.
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.pageBackground.withValues(alpha: 0.25),
                  colors.pageBackground.withValues(alpha: 0.25),
                  colors.pageBackground.withValues(alpha: 0),
                ],
                stops: [0, (1 - 12 / topInset).clamp(0.0, 1.0), 1],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 상태 표시줄 + 앱바 높이. [BookBandAppBar] 아래에서 본문이 시작하는 위치다.
double bookBandTopInset(BuildContext context) =>
    MediaQuery.paddingOf(context).top + kToolbarHeight;
