import 'dart:async';

/// Stateful streaming filter that removes `<think>...</think>` blocks emitted
/// by reasoning models such as Qwen3, even when tags are split across chunks.
class ThinkTagFilter {
  static const String _openTag = '<think>';
  static const String _closeTag = '</think>';

  bool _insideThink = false;
  String _buffer = '';
  bool _trimmedLeadingAfterThink = false;

  /// Processes a single incoming chunk and returns the safe visible text.
  String addChunk(String chunk) {
    _buffer += chunk;
    final output = StringBuffer();

    while (_buffer.isNotEmpty) {
      if (_insideThink) {
        final closeIdx = _buffer.indexOf(_closeTag);
        if (closeIdx != -1) {
          _buffer = _buffer.substring(closeIdx + _closeTag.length);
          _insideThink = false;
          _trimmedLeadingAfterThink = false;
        } else {
          // Keep tail that might be a partial `</think>`
          final keep = _partialSuffixMatch(_buffer, _closeTag);
          _buffer = _buffer.substring(_buffer.length - keep);
          break;
        }
      } else {
        if (!_trimmedLeadingAfterThink && _buffer.isNotEmpty) {
          final stripped = _buffer.replaceFirst(RegExp(r'^\s+'), '');
          if (stripped.isEmpty && _buffer.isNotEmpty) {
            _buffer = '';
            break;
          }
          _buffer = stripped;
          _trimmedLeadingAfterThink = true;
        }

        final openIdx = _buffer.indexOf(_openTag);
        if (openIdx != -1) {
          if (openIdx > 0) {
            output.write(_buffer.substring(0, openIdx));
          }
          _buffer = _buffer.substring(openIdx + _openTag.length);
          _insideThink = true;
        } else {
          final keep = _partialSuffixMatch(_buffer, _openTag);
          final emitLen = _buffer.length - keep;
          if (emitLen > 0) {
            output.write(_buffer.substring(0, emitLen));
            _buffer = _buffer.substring(emitLen);
          }
          break;
        }
      }
    }

    return output.toString();
  }

  /// Flushes any remaining buffered text when the stream finishes.
  String flush() {
    if (_insideThink) {
      _buffer = '';
      _insideThink = false;
      return '';
    }
    final remaining = _buffer;
    _buffer = '';
    return remaining;
  }

  int _partialSuffixMatch(String text, String tag) {
    final maxLen = tag.length - 1;
    for (int len = maxLen; len >= 1; len--) {
      if (text.length >= len &&
          text.substring(text.length - len) == tag.substring(0, len)) {
        return len;
      }
    }
    return 0;
  }

  /// Transforms a token stream by stripping `<think>...</think>` blocks.
  static Stream<String> bind(Stream<String> source) async* {
    final filter = ThinkTagFilter();
    await for (final chunk in source) {
      final cleaned = filter.addChunk(chunk);
      if (cleaned.isNotEmpty) {
        yield cleaned;
      }
    }
    final tail = filter.flush();
    if (tail.isNotEmpty) {
      yield tail;
    }
  }
}
