import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../providers/home_widget_opacity_provider.dart';

/// 위젯 설정(이후 다른 위젯 설정도 여기에 둔다). 바탕 불투명도를 고르면 위의 미리보기에 바로 보이고,
/// 손을 떼면 저장해 홈 화면에 놓인 위젯에 반영한다(Android 전용 — 설정 화면이
/// Android에서만 이 행을 보여준다).
class HomeWidgetSettingsScreen extends ConsumerStatefulWidget {
  const HomeWidgetSettingsScreen({super.key});

  @override
  ConsumerState<HomeWidgetSettingsScreen> createState() =>
      _HomeWidgetSettingsScreenState();
}

class _HomeWidgetSettingsScreenState
    extends ConsumerState<HomeWidgetSettingsScreen> {
  /// 슬라이더를 끄는 동안의 값(손을 떼기 전에는 저장하지 않는다).
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final saved = ref.watch(homeWidgetOpacityProvider);
    final opacity = _dragging ?? saved;

    return Scaffold(
      appBar: AppBar(
        title: const AppBarTitle('위젯 설정'),
        backgroundColor: colors.pageBackground,
        foregroundColor: colors.textStrong,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _WidgetPreview(opacity: opacity),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  '배경 불투명도',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textStrong,
                  ),
                ),
              ),
              Text(
                '$opacity%',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.accentForeground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Slider(
            value: opacity.toDouble(),
            max: 100,
            divisions: 100 ~/ HomeWidgetOpacityController.step,
            label: '$opacity%',
            onChanged: (value) => setState(() => _dragging = value.round()),
            onChangeEnd: (value) {
              setState(() => _dragging = null);
              ref
                  .read(homeWidgetOpacityProvider.notifier)
                  .select(value.round());
            },
          ),
          Text(
            '낮출수록 배경화면이 비쳐 보여요. 글자와 버튼은 그대로예요.',
            style: TextStyle(fontSize: 13, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// 위젯 색(홈 화면 위젯은 기기의 라이트/다크를 따른다 — Android
/// `res/values(-night)/widget_colors.xml`과 같은 값).
class _WidgetPalette {
  const _WidgetPalette._({
    required this.background,
    required this.textStrong,
    required this.textMuted,
    required this.progress,
    required this.track,
  });

  static const light = _WidgetPalette._(
    background: Color(0xFFFFFFFF),
    textStrong: Color(0xFF27311F),
    textMuted: Color(0xFF626E5B),
    progress: Color(0xFF627D3E),
    track: Color(0xFFDDE5D2),
  );

  static const dark = _WidgetPalette._(
    background: Color(0xFF1A1A1A),
    textStrong: Color(0xFFF0F0F0),
    textMuted: Color(0xFFB0B0B0),
    progress: Color(0xFFB1CC76),
    track: Color(0xFF3A3A3A),
  );

  final Color background;
  final Color textStrong;
  final Color textMuted;
  final Color progress;
  final Color track;
}

/// 배경화면 위에 놓인 "지금 읽는 책" 한 줄 위젯 모양의 미리보기.
class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview({required this.opacity});

  final int opacity;

  @override
  Widget build(BuildContext context) {
    final palette = MediaQuery.platformBrightnessOf(context) == Brightness.dark
        ? _WidgetPalette.dark
        : _WidgetPalette.light;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: DecoratedBox(
        // 투명도가 잘 보이도록 배경화면 느낌의 그러데이션 위에 놓는다.
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7FA6C9), Color(0xFFB5C98A), Color(0xFFE8B46A)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
          child: Container(
            height: 92,
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: palette.background.withValues(alpha: opacity / 100),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                AspectRatio(
                  aspectRatio: 2 / 3,
                  child: Image.asset(
                    'assets/images/widget_preview_cover.png',
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _PreviewInfo(palette: palette)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewInfo extends StatelessWidget {
  const _PreviewInfo({required this.palette});

  final _WidgetPalette palette;

  @override
  Widget build(BuildContext context) {
    const tabular = [FontFeature.tabularFigures()];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '북꾸러미',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: palette.textStrong,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '북꾸러미 편집부',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ],
              ),
            ),
            Icon(
              PhosphorIconsRegular.caretLeft,
              size: 18,
              color: palette.textMuted,
            ),
            const SizedBox(width: 4),
            Text(
              '1/3',
              style: TextStyle(
                fontSize: 13,
                color: palette.textMuted,
                fontFeatures: tabular,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 18,
              color: palette.textMuted,
            ),
            const SizedBox(width: 4),
          ],
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '120 / 300쪽',
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.textStrong,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              Text(
                '40%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: palette.progress,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: 0.4,
              minHeight: 4,
              color: palette.progress,
              backgroundColor: palette.track,
            ),
          ),
        ),
      ],
    );
  }
}
