import 'dart:io';

import 'package:flutter/material.dart';
import 'package:metro_ui/metro_ui.dart';

/// Windows 8 时代 Modern UI (Metro) 亮色克制色彩规范。
///
/// 遵循微软 Windows 8 / Office 2013 的“单一主色 + 同色系邻近色 + 语义警示色”原则：
/// - 主品牌色：Metro Blue (#0072C6)
/// - 深蓝层级：Metro Deep Blue (#094AB2)
/// - 邻近青绿：Metro Dark Teal (#008299)
/// - 语义状态：成功绿 (#008A00) / 警示红 (#AC193D) / 中性钢灰 (#5B6B7C)
/// 在纯白 (#FFFFFF) 与浅灰 (#F3F3F3) 画布上，仅将大色块聚焦于核心数据磁贴与主操作。
class MetroAppTheme {
  MetroAppTheme._();

  // 基础表面色（Windows 8 Light Metro）
  static const Color canvas = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF3F3F3);
  static const Color surfaceElevated = Color(0xFFEAEAEA);
  static const Color surfaceHover = Color(0xFFE0E0E0);
  static const Color codeSurface = Color(0xFFF8F9FA);
  static const Color borderSubtle = Color(0xFFDCDCDC);
  static const Color borderStrong = Color(0xFF999999);

  // 文本色
  static const Color textPrimary = Color(0xFF111111);
  static const Color textSecondary = Color(0xFF555555);
  static const Color textMuted = Color(0xFF767676);

  // 核心协调色盘（以经典 Windows 8 蓝青体系为核心，克制用色）
  static const Color primary = Color(0xFF0072C6); // Windows 8 Metro Blue
  static const Color primaryDeep = Color(0xFF094AB2); // Deep Metro Blue
  static const Color secondary = Color(0xFF008299); // Metro Dark Teal
  static const Color slate = Color(0xFF4A5B6C); // Neutral Metro Slate

  // 语义色（仅用于真实状态：在线/命中健康、淘汰/删除警示）
  static const Color statusOnline = Color(0xFF008A00);
  static const Color statusWarning = Color(0xFFD24726);
  static const Color statusError = Color(0xFFAC193D);
  static const Color selectionBg = Color(0x380072C6);

  static MetroThemeData buildMetroTheme() {
    return MetroThemeData.light(accentColor: primary).copyWith(
      tileTheme: const MetroTileThemeData(extent: 148, spacing: 10),
    );
  }

  static ThemeData buildMaterialTheme() {
    return ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: canvas,
      colorScheme: const ColorScheme.light(
        primary: primary,
        secondary: secondary,
        surface: surface,
        error: statusError,
      ),
      dividerColor: borderSubtle,
      scrollbarTheme: ScrollbarThemeData(
        radius: Radius.zero,
        crossAxisMargin: 0,
        mainAxisMargin: 0,
        minThumbLength: 36,
        thickness: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return 10.0;
          }
          return 8.0;
        }),
        trackVisibility: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged);
        }),
        trackColor: const WidgetStatePropertyAll(Color(0xFFF0F0F0)),
        trackBorderColor: const WidgetStatePropertyAll(Colors.transparent),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) {
            return const Color(0xFF666666);
          }
          if (states.contains(WidgetState.hovered)) {
            return const Color(0xFF999999);
          }
          return const Color(0xFFC2C2C2);
        }),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        selectionColor: selectionBg,
        cursorColor: textPrimary,
        selectionHandleColor: primary,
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

  /// Windows 8 经典大号轻体页面主标题。
  static const TextStyle pageTitleStyle = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w300,
    letterSpacing: -0.4,
    color: textPrimary,
  );

  /// 扁平直角输入框统一样式（2px 边框 + 5px 上下内边距 + 20px 行高 = 34px，与 compactButtonStyle 像素级等高）。
  static MetroTextFieldStyle compactInputStyle({bool mono = false}) {
    return MetroTextFieldStyle(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      textStyle: WidgetStatePropertyAll(
        mono
            ? monoStyle(fontSize: 13, height: 1.54, color: textPrimary)
            : const TextStyle(
                fontSize: 13,
                height: 1.54,
                color: textPrimary,
              ),
      ),
    );
  }

  /// 紧凑型 Metro 按钮样式（固定 34px 高度，与 compactInputStyle 像素级齐平）。
  static MetroButtonStyle compactButtonStyle({
    Color? backgroundColor,
    Color? foregroundColor,
    Color? borderColor,
  }) {
    return MetroButtonStyle(
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
      backgroundColor: backgroundColor != null
          ? WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return surfaceElevated;
              }
              if (states.contains(WidgetState.pressed)) {
                return Color.lerp(backgroundColor, Colors.black, 0.16);
              }
              if (states.contains(WidgetState.hovered)) {
                return Color.lerp(backgroundColor, Colors.white, 0.10);
              }
              return backgroundColor;
            })
          : null,
      foregroundColor: foregroundColor != null
          ? WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return textMuted;
              }
              return foregroundColor;
            })
          : null,
      borderColor:
          borderColor != null ? WidgetStatePropertyAll(borderColor) : null,
      borderWidth:
          backgroundColor != null ? const WidgetStatePropertyAll(0) : null,
    );
  }
}

/// 跨平台 Windows 8 Metro 风格滚动行为：在 macOS 上也强制使用 0px 直角扁平滚动条，
/// 避免 Flutter 默认回退为圆角 CupertinoScrollbar。
class MetroScrollBehavior extends MaterialScrollBehavior {
  const MetroScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (axisDirectionToAxis(details.direction)) {
      case Axis.horizontal:
        return child;
      case Axis.vertical:
        return Scrollbar(
          controller: details.controller,
          child: child,
        );
    }
  }
}
