import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';

/// Windows 11 默认日间 Fluent UI 主题（标准 Fluent 蓝 #0078D4 + 白灰表面层级）。
class FluentAppTheme {
  FluentAppTheme._();

  static const Color surfacePrimary = Color(0xFFFFFFFF);
  static const Color surfaceSecondary = Color(0xFFF9F9F9);
  static const Color surfaceShell = Color(0xFFF3F3F3);
  static const Color surfaceHover = Color(0xFFEBEBEB);
  static const Color selectionBg = Color(0xFFCCE4F7);
  static const Color borderSubtle = Color(0xFFE5E5E5);
  static const Color textPrimary = Color(0xFF18181B);
  static const Color textSecondary = Color(0xFF52525B);
  static const Color statusOnline = Color(0xFF16A34A);
  static const Color statusError = Color(0xFFDC2626);
  static const Color statusErrorBg = Color(0xFFFEE2E2);

  /// Windows 11 官方默认强调色（Fluent Blue #0078D4）。
  static AccentColor get accentColor => Colors.blue;

  static FluentThemeData build() {
    return FluentThemeData(
      brightness: Brightness.light,
      accentColor: accentColor,
      scaffoldBackgroundColor: surfaceShell,
      visualDensity: VisualDensity.standard,
      focusTheme: FocusThemeData(
        glowFactor: 0.0,
        primaryBorder: BorderSide(color: accentColor, width: 1.5),
      ),
      navigationPaneTheme: NavigationPaneThemeData(
        backgroundColor: surfaceShell,
        highlightColor: accentColor,
      ),
    );
  }

  static final String _monoFontFamily = Platform.isMacOS
      ? 'SF Mono'
      : Platform.isWindows
          ? 'Consolas'
          : 'monospace';

  /// 返回跨平台等宽字体样式（用于 Key / Value / JSON / CLI）。
  static TextStyle monoStyle({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w400,
    Color color = textPrimary,
    double? height,
  }) {
    return TextStyle(
      fontFamily: _monoFontFamily,
      fontFamilyFallback: const ['Menlo', 'Monaco', 'Consolas', 'monospace'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );
  }
}
