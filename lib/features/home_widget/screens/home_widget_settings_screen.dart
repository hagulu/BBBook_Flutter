import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../providers/home_widget_opacity_provider.dart';
import '../providers/home_widget_theme_provider.dart';

/// 위젯 설정(이후 다른 위젯 설정도 여기에 둔다). 테마와 바탕 불투명도를 고르면
/// 위의 미리보기에 바로 보이고, 저장해 홈 화면에 놓인 위젯에 반영한다. 바탕
/// 불투명도는 iOS 위젯이 지원하지 않아 Android에서만 보인다.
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
    final theme = ref.watch(homeWidgetThemeProvider);
    final supportsOpacity = Platform.isAndroid;
    final opacity = supportsOpacity ? _dragging ?? saved : 100;
    final dark = switch (theme) {
      HomeWidgetTheme.light => false,
      HomeWidgetTheme.dark => true,
      HomeWidgetTheme.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };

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
          _WidgetPreview(
            opacity: opacity,
            palette: dark ? _WidgetPalette.dark : _WidgetPalette.light,
          ),
          const SizedBox(height: 28),
          _SettingLabel('테마'),
          const SizedBox(height: 12),
          SegmentedButton<HomeWidgetTheme>(
            expandedInsets: EdgeInsets.zero,
            style: const ButtonStyle(
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              ),
            ),
            segments: const [
              ButtonSegment(
                value: HomeWidgetTheme.system,
                label: _ThemeLabel(
                  icon: PhosphorIconsRegular.deviceMobile,
                  label: '시스템',
                ),
              ),
              ButtonSegment(
                value: HomeWidgetTheme.light,
                label: _ThemeLabel(
                  icon: PhosphorIconsRegular.sun,
                  label: '라이트',
                ),
              ),
              ButtonSegment(
                value: HomeWidgetTheme.dark,
                label: _ThemeLabel(
                  icon: PhosphorIconsRegular.moon,
                  label: '다크',
                ),
              ),
            ],
            selected: {theme},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => ref
                .read(homeWidgetThemeProvider.notifier)
                .select(selection.single),
          ),
          if (supportsOpacity) ...[
            const SizedBox(height: 32),
            Row(
              children: [
                const Expanded(child: _SettingLabel('배경 불투명도')),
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
        ],
      ),
    );
  }
}

class _SettingLabel extends StatelessWidget {
  const _SettingLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppColors.of(context).textStrong,
      ),
    );
  }
}

/// 앱 설정의 화면 테마 선택과 같은 모양(아이콘 위, 이름 아래).
class _ThemeLabel extends StatelessWidget {
  const _ThemeLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20),
        const SizedBox(height: 5),
        Text(label, textAlign: TextAlign.center),
      ],
    );
  }
}

/// 위젯 색(Android `res/values(-night)/widget_colors.xml`과 같은 값).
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
  const _WidgetPreview({required this.opacity, required this.palette});

  final int opacity;
  final _WidgetPalette palette;

  @override
  Widget build(BuildContext context) {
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
                child: Text.rich(
                  TextSpan(
                    children: [
                      // 위젯처럼 현재 쪽 숫자를 굵게.
                      TextSpan(
                        text: '120',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: ' / 300쪽'),
                    ],
                  ),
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
