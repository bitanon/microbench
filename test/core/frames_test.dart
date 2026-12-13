// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/src/frames.dart';
import 'package:test/test.dart';

/// What a [FrameReader] allowed to write [paths] makes of [lines]: the
/// lines it passes on, and the files it writes, in order.
({List<String> lines, List<(String, String)> files}) read(
  List<String> lines, [
  Set<String> paths = const {'out.md'},
]) {
  final passed = <String>[];
  final files = <(String, String)>[];
  final reader = FrameReader(paths,
      onLine: passed.add, onFile: (path, text) => files.add((path, text)));
  lines.forEach(reader.add);
  reader.close();
  return (lines: passed, files: files);
}

void main() {
  group('frame', () {
    test('a marker naming the file, its lines, a closing marker', () {
      expect(frame('out.md', 'a\nb\n'), [
        '#microbench:file "out.md"',
        'a',
        'b',
        '#microbench:end "out.md"',
      ]);
    });

    test('the path is JSON, so any name survives', () {
      expect(frame(r'dir\a "b".md', '').first,
          r'#microbench:file "dir\\a \"b\".md"');
    });

    test('empty text: the markers alone', () {
      expect(frame('x', ''), ['#microbench:file "x"', '#microbench:end "x"']);
    });
  });

  group('FrameReader', () {
    test('writes a framed file it may write; passes the other lines', () {
      final r = read(['before', ...frame('out.md', '| a |\n| b |\n'), 'after']);
      expect(r.lines, ['before', 'after']);
      expect(r.files, [('out.md', '| a |\n| b |\n')]);
    });

    test('round trip: text ends with a newline unless empty', () {
      for (final (text, expected) in [
        ('a\nb\n', 'a\nb\n'),
        ('a\nb', 'a\nb\n'),
        ('\n\nx\n', '\n\nx\n'),
        ('', ''),
      ]) {
        expect(read(frame('out.md', text)).files.single.$2, expected,
            reason: text);
      }
    });

    test('passes on the frame of a file it may not write', () {
      final lines = frame('../secret.txt', 'x\n');
      final r = read(lines);
      expect(r.lines, lines);
      expect(r.files, isEmpty);
    });

    test('a marker whose name is not JSON is an ordinary line', () {
      final r = read(['#microbench:file out.md', 'x']);
      expect(r.lines, ['#microbench:file out.md', 'x']);
    });

    test('inside a file, other markers are its text', () {
      final r = read([
        '#microbench:file "out.md"',
        '#microbench:file "out.md"',
        '#microbench:end "other.md"',
        '#microbench:end "out.md"',
      ]);
      expect(r.files, [
        ('out.md', '#microbench:file "out.md"\n#microbench:end "other.md"\n')
      ]);
    });

    test('a file left open at the end is passed on as it came', () {
      final r = read(['#microbench:file "out.md"', 'a']);
      expect(r.lines, ['#microbench:file "out.md"', 'a']);
      expect(r.files, isEmpty);
    });

    test('several files, in order', () {
      final r = read([
        ...frame('a.jsonl', '{}\n'),
        ...frame('b.md', 'x\n'),
      ], {
        'a.jsonl',
        'b.md'
      });
      expect(r.files, [('a.jsonl', '{}\n'), ('b.md', 'x\n')]);
    });
  });
}
