// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The option parser behind microbench and its runner, which follows the
// rules of package:args (https://pub.dev/packages/args).

import 'package:microbench/src/args.dart';
import 'package:microbench/src/run_main.dart'
    show otherOptions, programOptions, programUsage, usageProblem;
import 'package:test/test.dart';

const _specs = [
  OptionSpec('quick', abbr: 'q', section: 'Length', help: 'short runs'),
  OptionSpec('verify', abbr: 'v', section: 'Length', help: 'check results'),
  OptionSpec('processes',
      abbr: 'p', valueName: 'N', section: 'Length', help: 'N processes'),
  OptionSpec('progress',
      valueName: 'MODE',
      allowed: ['auto', 'off'],
      section: 'Output',
      help: 'how progress shows'),
  OptionSpec('out',
      abbr: 'o',
      valueName: 'FILE',
      multiple: true,
      section: 'Output',
      help: 'also write to FILE'),
  OptionSpec('only',
      valueName: 'X', allowed: ['one'], section: 'Output', help: 'one'),
];

ParsedArgs parse(List<String> args, {bool positionals = false}) =>
    parseArgs(args, _specs, positionals: positionals);

void main() {
  group('parseArgs', () {
    test('long options: --name=value, --name value, and flags', () {
      final a = parse(['--quick', '--processes=3', '--progress', 'off']);
      expect(a.has('quick'), isTrue);
      expect(a['quick'], isNull);
      expect(a['processes'], '3');
      expect(a['progress'], 'off');
      expect(a.has('verify'), isFalse);
      expect(a['verify'], isNull);
      expect(a.all('out'), isEmpty);
    });

    test('short options: -p 3, -p3, and grouped flags', () {
      for (final args in [
        ['-p', '3'],
        ['-p3'],
        ['--processes', '3'],
        ['--processes=3'],
      ]) {
        expect(parse(args)['processes'], '3', reason: '$args');
      }
      final grouped = parse(['-qv']);
      expect([grouped.has('quick'), grouped.has('verify')], [true, true]);
    });

    test('a valued letter ends a group: the rest, or the next argument', () {
      final rest = parse(['-qp3']);
      expect([rest.has('quick'), rest['processes']], [true, '3']);
      final next = parse(['-qp', '3']);
      expect([next.has('quick'), next['processes']], [true, '3']);
    });

    test('the next argument is the value even if it starts with -', () {
      expect(parse(['--out', '--quick'])['out'], '--quick');
      expect(parse(['-o', '-q'])['out'], '-q');
    });

    test('an empty value, and the last value of a single option', () {
      expect(parse(['--out='])['out'], '');
      expect(parse(['-p1', '--processes=2'])['processes'], '2');
    });

    test('a multiple option keeps every value, in order', () {
      final a = parse(['-o', 'a.md', '--quick', '--out=b.json', '-oc.html']);
      expect(a.all('out'), ['a.md', 'b.json', 'c.html']);
      expect(a['out'], 'c.html');
    });

    test('-- ends the options; it and what follows are the rest', () {
      final a = parse(['--quick', '--', '--verify', 'x']);
      expect(a.has('verify'), isFalse);
      expect(a.rest, ['--', '--verify', 'x']);
      expect(parse(['--quick']).rest, isEmpty);
    });

    test('positional arguments, between options, and a lone -', () {
      final a = parse(['a', '--quick', 'b', '-', '--', 'c'], positionals: true);
      expect(a.positionals, ['a', 'b', '-']);
      expect(a.rest, ['--', 'c']);
    });

    test('canonical: --name and --name=value, in the order first given', () {
      final a = parse(['-o', 'a', '-qp', '2', '--out=b', '-p3', '--', 'x']);
      expect(a.canonical(), ['--out=a', '--out=b', '--quick', '--processes=3']);
      expect(a.canonical(except: {'out', 'quick'}), ['--processes=3']);
    });
  });

  group('parseArgs rejection', () {
    // What each input is, the input, and its message and source.
    final bad = <String, (List<String>, String, Object?)>{
      'a misspelled option': (
        ['--prosesses=3'],
        'unknown option --prosesses; did you mean --processes?',
        null,
      ),
      'the start of only one option': (
        ['--proc'],
        'unknown option --proc; did you mean --processes?',
        null,
      ),
      'the start of two options': (['--pro'], 'unknown option --pro', null),
      'nothing close': (['--zzzzzzz'], 'unknown option --zzzzzzz', null),
      'no name': (['--=1'], 'unknown option --', null),
      'an unknown letter': (['-qx'], 'unknown option -x', null),
      'a long option without its value': (
        ['--processes'],
        '--processes needs a value',
        null,
      ),
      'a letter without its value': (['-qp'], '-p needs a value', null),
      'a flag with a value': (
        ['--quick=1'],
        '--quick takes no value',
        '--quick=1'
      ),
      'a value not allowed': (
        ['--progress=loud'],
        '--progress must be auto or off',
        'loud',
      ),
      'the only value allowed': (['--only=two'], '--only must be one', 'two'),
      'a positional argument': (['--quick', 'x'], 'unexpected argument', 'x'),
    };
    bad.forEach((what, input) {
      final (args, message, source) = input;
      test(what, () {
        expect(
          () => parse(args),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', message)
              .having((e) => e.source, 'source', source)),
        );
      });
    });
  });

  group('usageOf', () {
    test('a section per heading, the short name first, help wrapped', () {
      final long = [
        ..._specs,
        const OptionSpec('words',
            section: 'Length',
            help: 'a help text long enough to wrap onto a second line, '
                'indented under the first one'),
      ];
      expect(usageOf(long), '''
Length
  -q, --quick          short runs
  -v, --verify         check results
  -p, --processes=N    N processes
      --words          a help text long enough to wrap onto a second line,
                       indented under the first one

Output
      --progress=MODE  how progress shows
  -o, --out=FILE       also write to FILE
      --only=X         one
''');
    });

    test('no line of the program usage is wider than 80 columns', () {
      for (final line in programUsage().split('\n')) {
        expect(line.length, lessThanOrEqualTo(80), reason: line);
      }
    });

    test('every option has its own name and letter', () {
      final all = [...programOptions, ...otherOptions];
      final names = {for (final o in all) o.name};
      final letters = [
        for (final o in all)
          if (o.abbr case final abbr?) abbr
      ];
      expect(names, hasLength(all.length));
      expect(letters.toSet(), hasLength(letters.length));
    });
  });

  test('usageProblem: the message, then the value it is about', () {
    expect(
        usageProblem(const FormatException('needs a value')), 'needs a value');
    expect(usageProblem(const FormatException('unexpected argument', 'x')),
        'unexpected argument: x');
  });
}
