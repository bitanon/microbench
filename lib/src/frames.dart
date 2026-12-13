// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

// A program compiled for the web cannot write files. It prints each file
// it would write between two marker lines instead, and the `microbench`
// runner, which reads its standard output, writes the files it asked for.

const _begin = '#microbench:file ';
const _end = '#microbench:end ';

/// The lines that carry [text], the content of the file at [path], on
/// standard output: a marker line naming the file, the lines of [text], and
/// a closing marker. [FrameReader] reads them back.
List<String> frame(String path, String text) {
  final name = jsonEncode(path);
  final lines = text.split('\n');
  // A final newline ends the last line rather than starting another.
  if (lines.last.isEmpty) lines.removeLast();
  return ['$_begin$name', ...lines, '$_end$name'];
}

/// Reads the standard output of a program compiled for the web, line by
/// line: it gives [onFile] each file framed by [frame] whose path is one of
/// [paths], and [onLine] every other line, frames of other paths included,
/// so a program can write only the files it was asked to.
final class FrameReader {
  /// Creates a reader.
  ///
  /// Parameters:
  /// - [paths]: the files the program may write.
  /// - [onLine]: receives each line that is not part of such a file.
  /// - [onFile]: receives each such file's path and text, which ends with a
  ///   newline unless it is empty.
  FrameReader(this.paths, {required this.onLine, required this.onFile});

  /// The files the program may write.
  final Set<String> paths;

  /// Receives each line that is not part of a file in [paths].
  final void Function(String line) onLine;

  /// Receives each file in [paths] and its text.
  final void Function(String path, String text) onFile;

  /// The path of the file being read, as its marker names it.
  String? _name;

  /// The lines of the file being read, its opening marker first.
  final _lines = <String>[];

  /// Reads the next line of output, without its line ending.
  void add(String line) {
    final name = _name;
    if (name == null) {
      if (line.startsWith(_begin) && _allowed(line.substring(_begin.length))) {
        _name = line.substring(_begin.length);
        _lines.add(line);
      } else {
        onLine(line);
      }
      return;
    }
    if (line == '$_end$name') {
      final text = _lines.skip(1).map((l) => '$l\n').join();
      onFile(jsonDecode(name) as String, text);
      _name = null;
      _lines.clear();
    } else {
      _lines.add(line);
    }
  }

  /// Ends the output: a file left open, as when the program stopped while
  /// writing it, goes to [onLine] as it came.
  void close() {
    _lines.forEach(onLine);
    _name = null;
    _lines.clear();
  }

  /// Whether [name], a JSON string, names one of [paths].
  bool _allowed(String name) {
    try {
      return paths.contains(jsonDecode(name));
    } on FormatException {
      return false;
    }
  }
}
