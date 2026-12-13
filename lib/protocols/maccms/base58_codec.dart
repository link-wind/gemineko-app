/// 标准 Bitcoin Base58 编解码器（用于兼容外部订阅链接的 Base58 载荷）。
///
/// 移植自 mangashelf (基线 0b72234) `Base58Codec.java`。
library;

import 'dart:convert';
import 'dart:typed_data';

class Base58Codec {
  Base58Codec._();

  static const String _alphabet =
      '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  static final List<int> _decodeTable = _buildDecodeTable();

  static List<int> _buildDecodeTable() {
    final List<int> table = List<int>.filled(128, -1);
    for (int i = 0; i < _alphabet.length; i++) {
      table[_alphabet.codeUnitAt(i)] = i;
    }
    return table;
  }

  /// 尝试将 Base58 文本解码为 UTF-8 字符串；若包含非 Base58 字符则抛出 [FormatException]。
  static String decodeUtf8(String input) {
    final Uint8List bytes = decode(input);
    return utf8.decode(bytes);
  }

  static Uint8List decode(String input) {
    final String trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Base58 输入不能为空');
    }

    int zeros = 0;
    while (zeros < trimmed.length && trimmed[zeros] == '1') {
      zeros++;
    }

    final Uint8List output = Uint8List(trimmed.length);
    int outStart = output.length;

    for (int i = zeros; i < trimmed.length; i++) {
      final int code = trimmed.codeUnitAt(i);
      if (code >= 128 || _decodeTable[code] < 0) {
        throw FormatException('包含非法 Base58 字符：${trimmed[i]}');
      }
      int carry = _decodeTable[code];
      int j = output.length - 1;
      while (carry != 0 || j >= outStart) {
        carry += 58 * output[j];
        output[j] = carry & 0xFF;
        carry >>= 8;
        j--;
      }
      outStart = j + 1;
    }

    final Uint8List result = Uint8List(zeros + (output.length - outStart));
    result.setRange(zeros, result.length, output, outStart);
    return result;
  }

  static String encode(Uint8List input) {
    if (input.isEmpty) return '';
    int zeros = 0;
    while (zeros < input.length && input[zeros] == 0) {
      zeros++;
    }
    final Uint8List copy = Uint8List.fromList(input);
    final List<int> encoded = <int>[];
    int start = zeros;
    while (start < copy.length) {
      int remainder = 0;
      for (int i = start; i < copy.length; i++) {
        final int digit = copy[i] & 0xFF;
        final int temp = remainder * 256 + digit;
        copy[i] = temp ~/ 58;
        remainder = temp % 58;
      }
      encoded.add(_alphabet.codeUnitAt(remainder));
      while (start < copy.length && copy[start] == 0) {
        start++;
      }
    }
    for (int i = 0; i < zeros; i++) {
      encoded.add(_alphabet.codeUnitAt(0));
    }
    return String.fromCharCodes(encoded.reversed);
  }
}
