import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// 面向 TCP 字节流的二进制安全读取器（O(N) 队列缓冲，避免大 Value 读取时的 O(N^2) 拷贝卡顿）。
/// 支持按行读取（\r\n 或 \n）以及按精确字节数读取（用于 Memcached VALUE 数据块）。
class SocketByteReader {
  SocketByteReader(Stream<Uint8List> stream)
      : _iterator = StreamIterator<Uint8List>(stream);

  final StreamIterator<Uint8List> _iterator;
  final ListQueue<Uint8List> _chunks = ListQueue<Uint8List>();
  int _headOffset = 0;
  int _totalAvailable = 0;

  /// 读取一行文本（去除末尾 \r\n 或 \n）。
  Future<String> readLine(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    final lineBuilder = BytesBuilder(copy: false);

    while (true) {
      while (_chunks.isNotEmpty) {
        final head = _chunks.first;
        for (var i = _headOffset; i < head.length; i++) {
          if (head[i] == 0x0a) {
            if (i > _headOffset) {
              lineBuilder.add(Uint8List.sublistView(head, _headOffset, i));
            }
            final consumed = (i - _headOffset) + 1;
            _advance(consumed);
            final bytes = lineBuilder.takeBytes();
            var end = bytes.length;
            if (end > 0 && bytes[end - 1] == 0x0d) {
              end--;
            }
            return utf8.decode(
              Uint8List.sublistView(bytes, 0, end),
              allowMalformed: true,
            );
          }
        }
        // 当前块无换行符，整块并入 lineBuilder 后继续下一块
        lineBuilder.add(
          _headOffset == 0
              ? head
              : Uint8List.sublistView(head, _headOffset, head.length),
        );
        _advance(head.length - _headOffset);
      }
      await _pullNext(deadline);
    }
  }

  /// 精确读取指定字节数。
  Future<Uint8List> readExact(int count, Duration timeout) async {
    if (count <= 0) {
      return Uint8List(0);
    }
    final deadline = DateTime.now().add(timeout);
    while (_totalAvailable < count) {
      await _pullNext(deadline);
    }

    // 快速路径：首块就足够
    final first = _chunks.first;
    final firstRemain = first.length - _headOffset;
    if (firstRemain >= count) {
      final result = Uint8List.fromList(
        Uint8List.sublistView(first, _headOffset, _headOffset + count),
      );
      _advance(count);
      return result;
    }

    // 多块拼接（仅拷贝一次，O(N)）
    final result = Uint8List(count);
    var written = 0;
    while (written < count) {
      final head = _chunks.first;
      final available = head.length - _headOffset;
      final need = count - written;
      final take = available < need ? available : need;
      result.setRange(written, written + take, head, _headOffset);
      written += take;
      _advance(take);
    }
    return result;
  }

  Future<void> cancel() async {
    await _iterator.cancel();
  }

  void _advance(int n) {
    _headOffset += n;
    _totalAvailable -= n;
    if (_chunks.isNotEmpty && _headOffset >= _chunks.first.length) {
      _chunks.removeFirst();
      _headOffset = 0;
    }
  }

  Future<void> _pullNext(DateTime deadline) async {
    final remain = deadline.difference(DateTime.now());
    if (remain <= Duration.zero) {
      throw TimeoutException('读取 Memcached 响应超时');
    }
    final hasNext = await _iterator.moveNext().timeout(
          remain,
          onTimeout: () => throw TimeoutException('读取 Memcached 响应超时'),
        );
    if (!hasNext) {
      throw StateError('Memcached 连接已关闭');
    }
    final chunk = _iterator.current;
    if (chunk.isEmpty) return;
    _chunks.addLast(chunk);
    _totalAvailable += chunk.length;
  }
}
