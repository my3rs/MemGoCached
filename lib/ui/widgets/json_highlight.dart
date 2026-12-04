import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fluent_ui/fluent_ui.dart';

import '../../theme/fluent_app_theme.dart';

/// 单次解码与 JSON 格式化结果（避免同一份数据在主线程被重复 jsonDecode）。
class DecodedValueResult {
  const DecodedValueResult({
    required this.rawText,
    required this.formattedJson,
    required this.isJson,
  });

  final String rawText;
  final String formattedJson;
  final bool isJson;
}

/// 轻量级 JSON 语法高亮与异步格式化工具（零外部依赖，适配日间专业工具主题）。
class JsonHighlighter {
  JsonHighlighter._();

  static const Color _keyColor = Color(0xFF1D4ED8); // 键名：深蓝
  static const Color _stringColor = Color(0xFF15803D); // 字符串值：深绿
  static const Color _numberColor = Color(0xFFB45309); // 数字：深琥珀
  static const Color _keywordColor = Color(0xFF7E22CE); // true/false/null：深紫
  static const Color _punctColor = Color(0xFF71717A); // 标点与括号：中性灰

  /// 超过该字符长度时降级为纯色渲染，防止超大 JSON 生成过多 TextSpan 导致排版掉帧。
  static const int maxHighlightLength = 30000;

  /// 超过该字节数时放入后台 Isolate 执行 UTF-8 解码与 JSON 格式化，避免主线程卡顿。
  static const int _isolateThresholdBytes = 12 * 1024;

  static final RegExp _tokenPattern = RegExp(
    r'("(?:\\.|[^"\\])*")\s*:|("(?:\\.|[^"\\])*")|\b(true|false|null)\b|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|([{}\[\],:])',
  );

  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

  /// 一次性完成 UTF-8 解码、JSON 合法性判定与缩进格式化；大文本自动切到后台 Isolate。
  static Future<DecodedValueResult> decodeAndFormatBytes(
    Uint8List bytes,
  ) async {
    if (bytes.length >= _isolateThresholdBytes) {
      return Isolate.run(() => _decodeAndFormatSync(bytes));
    }
    return _decodeAndFormatSync(bytes);
  }

  /// 同步解码与格式化（小文本直接执行，大文本由 Isolate 调用）。
  static DecodedValueResult _decodeAndFormatSync(Uint8List bytes) {
    final rawText = utf8.decode(bytes, allowMalformed: true);
    if (bytes.isEmpty) {
      return DecodedValueResult(
        rawText: rawText,
        formattedJson: rawText,
        isJson: false,
      );
    }

    // 快速跳过前导空白，仅对 '{' 或 '[' 开头的数据尝试 jsonDecode
    var i = 0;
    while (i < bytes.length &&
        (bytes[i] == 0x20 ||
            bytes[i] == 0x09 ||
            bytes[i] == 0x0a ||
            bytes[i] == 0x0d)) {
      i++;
    }
    if (i >= bytes.length) {
      return DecodedValueResult(
        rawText: rawText,
        formattedJson: rawText,
        isJson: false,
      );
    }
    final first = bytes[i];
    if (first != 0x7b && first != 0x5b) {
      return DecodedValueResult(
        rawText: rawText,
        formattedJson: rawText,
        isJson: false,
      );
    }

    try {
      final decoded = jsonDecode(rawText);
      if (decoded is Map || decoded is List) {
        return DecodedValueResult(
          rawText: rawText,
          formattedJson: _prettyEncoder.convert(decoded),
          isJson: true,
        );
      }
    } catch (_) {}

    return DecodedValueResult(
      rawText: rawText,
      formattedJson: rawText,
      isJson: false,
    );
  }

  /// 格式化已有 JSON 字符串；大文本自动走后台 Isolate。
  static Future<String> formatJsonStringAsync(String raw) async {
    if (raw.length >= _isolateThresholdBytes) {
      return Isolate.run(() => _formatJsonStringSync(raw));
    }
    return _formatJsonStringSync(raw);
  }

  static String _formatJsonStringSync(String raw) {
    try {
      final parsed = jsonDecode(raw);
      return _prettyEncoder.convert(parsed);
    } catch (_) {
      return raw;
    }
  }

  /// 将格式化后的 JSON 字符串转为带语法高亮的 [TextSpan]。
  static TextSpan buildSpan(String formattedJson) {
    final baseStyle = FluentAppTheme.monoStyle(height: 1.55);
    if (formattedJson.length > maxHighlightLength) {
      return TextSpan(text: formattedJson, style: baseStyle);
    }

    final children = <InlineSpan>[];
    var cursor = 0;

    for (final match in _tokenPattern.allMatches(formattedJson)) {
      if (match.start > cursor) {
        children.add(
          TextSpan(text: formattedJson.substring(cursor, match.start)),
        );
      }

      if (match.group(1) != null) {
        // 键名 + 冒号：键名深蓝加粗，冒号中性灰
        final keyToken = match.group(1)!;
        final full = match.group(0)!;
        final colonTail = full.substring(keyToken.length);
        children.add(
          TextSpan(
            text: keyToken,
            style: const TextStyle(
              color: _keyColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        children.add(
          TextSpan(
            text: colonTail,
            style: const TextStyle(color: _punctColor),
          ),
        );
      } else if (match.group(2) != null) {
        children.add(
          TextSpan(
            text: match.group(2),
            style: const TextStyle(color: _stringColor),
          ),
        );
      } else if (match.group(3) != null) {
        children.add(
          TextSpan(
            text: match.group(3),
            style: const TextStyle(
              color: _keywordColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      } else if (match.group(4) != null) {
        children.add(
          TextSpan(
            text: match.group(4),
            style: const TextStyle(color: _numberColor),
          ),
        );
      } else if (match.group(5) != null) {
        children.add(
          TextSpan(
            text: match.group(5),
            style: const TextStyle(color: _punctColor),
          ),
        );
      }

      cursor = match.end;
    }

    if (cursor < formattedJson.length) {
      children.add(TextSpan(text: formattedJson.substring(cursor)));
    }

    return TextSpan(style: baseStyle, children: children);
  }
}

/// 支持实时 JSON 语法高亮的可编辑控制器（带文本缓存，光标移动零重复解析）。
class JsonHighlightController extends TextEditingController {
  JsonHighlightController({super.text});

  String? _cachedText;
  TextSpan? _cachedSpan;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_cachedText != text || _cachedSpan == null) {
      _cachedText = text;
      _cachedSpan = JsonHighlighter.buildSpan(text);
    }
    return _cachedSpan!;
  }
}
