#!/usr/bin/env python3
"""홈 화면 위젯의 라이트/다크 고정 테마용 레이아웃·드로어블 사본을 만든다.

위젯 설정에서 테마를 "라이트"나 "다크"로 고르면 기기 다크 모드와 상관없이 그 색으로
그려야 한다. RemoteViews는 런처가 기기 설정으로 리소스를 풀기 때문에, 기본 레이아웃
(`@color/widget_*` — values/values-night로 기기 설정을 따름)과 별도로 색을 고정한
`*_light`·`*_dark` 사본을 둔다.

기본 위젯 레이아웃이나 색 드로어블을 고친 뒤에는 이 스크립트를 다시 실행한다.
    python3 scripts/generate_widget_theme_variants.py
"""

import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent / 'android/app/src/main/res'
LAYOUTS = [
    'widget_message', 'widget_mini_row', 'widget_part_cover', 'widget_part_progress',
    'widget_part_switcher', 'widget_quick_bottom', 'widget_reading_row',
    'widget_reading_square', 'widget_reading_wide',
]
# 색 리소스를 참조하는 드로어블(아이콘은 레이아웃의 tint로 물들이므로 제외).
DRAWABLES = [
    'widget_background', 'widget_button_background', 'widget_cover_placeholder',
    'widget_icon_button_background', 'widget_progress',
]
THEMES = ['light', 'dark']
HEADER = '<!-- 자동 생성: scripts/generate_widget_theme_variants.py ({theme} 고정). 직접 고치지 말 것. -->\n'


def themed(text: str, theme: str) -> str:
    text = re.sub(r'@color/widget_(\w+)', rf'@color/widget_{theme}_\1', text)
    for name in DRAWABLES:
        text = re.sub(rf'@drawable/{name}\b', f'@drawable/{name}_{theme}', text)
    for name in LAYOUTS:
        text = re.sub(rf'@layout/{name}\b', f'@layout/{name}_{theme}', text)
    return text


def write(folder: str, name: str, theme: str) -> None:
    source = (ROOT / folder / f'{name}.xml').read_text()
    body = themed(source, theme)
    declaration, rest = body.split('\n', 1)
    (ROOT / folder / f'{name}_{theme}.xml').write_text(
        declaration + '\n' + HEADER.format(theme=theme) + rest
    )


def write_colors() -> None:
    def colors(folder: str) -> dict:
        text = (ROOT / folder / 'widget_colors.xml').read_text()
        return dict(re.findall(r'<color name="widget_(\w+)">(#[0-9A-Fa-f]+)</color>', text))

    lines = ['<?xml version="1.0" encoding="utf-8"?>',
             HEADER.format(theme='light·dark').rstrip(),
             '<resources>']
    for theme, folder in (('light', 'values'), ('dark', 'values-night')):
        for name, value in colors(folder).items():
            lines.append(f'    <color name="widget_{theme}_{name}">{value}</color>')
    lines.append('</resources>\n')
    (ROOT / 'values/widget_colors_fixed.xml').write_text('\n'.join(lines))


if __name__ == '__main__':
    for theme in THEMES:
        for name in LAYOUTS:
            write('layout', name, theme)
        for name in DRAWABLES:
            write('drawable', name, theme)
    write_colors()
    print('generated widget theme variants')
