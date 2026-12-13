// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// One command-line option: a flag such as `--quick`, or an option that
/// takes a value, such as `--processes=N`.
final class OptionSpec {
  /// Creates an option.
  const OptionSpec(
    this.name, {
    required this.section,
    required this.help,
    this.abbr,
    this.valueName,
    this.allowed,
    this.multiple = false,
  });

  /// The long name, without the leading `--`.
  final String name;

  /// The one-letter short name, without the leading `-`, if any.
  final String? abbr;

  /// What the value stands for in the help, such as `N`; `null` for a flag.
  final String? valueName;

  /// The only values accepted, if limited.
  final List<String>? allowed;

  /// Whether the option may be given more than once, keeping every value.
  /// Otherwise the last value wins.
  final bool multiple;

  /// The help text: one sentence, wrapped when shown.
  final String help;

  /// The heading the option is listed under.
  final String section;

  /// Whether the option takes a value.
  bool get takesValue => valueName != null;
}

/// A command line split into options, positional arguments and the
/// arguments after `--`.
final class ParsedArgs {
  ParsedArgs._(this._values, this.positionals, this.rest);

  /// Option name to its values, in the order the options were first given;
  /// a flag has none.
  final Map<String, List<String>> _values;

  /// The arguments that are not options, before any `--`.
  final List<String> positionals;

  /// The `--` and every argument after it; empty without a `--`.
  final List<String> rest;

  /// Whether the option [name] was given.
  bool has(String name) => _values.containsKey(name);

  /// The last value of the option [name]; `null` if not given.
  String? operator [](String name) {
    final values = _values[name];
    return values == null || values.isEmpty ? null : values.last;
  }

  /// Every value of the option [name], in order.
  List<String> all(String name) => _values[name] ?? const [];

  /// The options as `--name` and `--name=value` arguments, in the order
  /// they were first given, leaving out those named in [except].
  List<String> canonical({Set<String> except = const {}}) {
    final out = <String>[];
    _values.forEach((name, values) {
      if (except.contains(name)) return;
      if (values.isEmpty) out.add('--$name');
      for (final value in values) {
        out.add('--$name=$value');
      }
    });
    return out;
  }
}

/// Parses [args] by [specs], following the rules of `package:args`:
/// `--name=value`, `--name value`, `-x value`, `-xvalue`, grouped flags
/// such as `-qv`, and `--`, after which nothing is an option.
///
/// Parameters:
/// - [args]: the command line.
/// - [specs]: the options accepted.
/// - [positionals]: whether arguments that are not options are accepted.
///
/// Throws:
/// - [FormatException] for an unknown option (naming a close match, if
///   any), a missing value, a flag given a value, a value not in
///   [OptionSpec.allowed], or a positional argument when not accepted.
ParsedArgs parseArgs(
  List<String> args,
  List<OptionSpec> specs, {
  bool positionals = false,
}) {
  final byName = {for (final s in specs) s.name: s};
  final byAbbr = {
    for (final s in specs)
      if (s.abbr case final abbr?) abbr: s,
  };
  final values = <String, List<String>>{};
  final found = <String>[];

  void add(OptionSpec spec, String? value) {
    final list = values.putIfAbsent(spec.name, () => []);
    if (value == null) return;
    final allowed = spec.allowed;
    if (allowed != null && !allowed.contains(value)) {
      throw FormatException(
          '--${spec.name} must be ${_either(allowed)}', value);
    }
    if (!spec.multiple) list.clear();
    list.add(value);
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      return ParsedArgs._(values, found, args.sublist(i));
    }
    if (arg.startsWith('--')) {
      final eq = arg.indexOf('=');
      final name = arg.substring(2, eq < 0 ? arg.length : eq);
      final spec = byName[name];
      if (spec == null) {
        throw FormatException(_unknown(name, byName.keys));
      }
      if (!spec.takesValue) {
        if (eq >= 0) throw FormatException('--$name takes no value', arg);
        add(spec, null);
      } else if (eq >= 0) {
        add(spec, arg.substring(eq + 1));
      } else if (i + 1 < args.length) {
        add(spec, args[++i]);
      } else {
        throw FormatException('--$name needs a value');
      }
    } else if (arg.length > 1 && arg.startsWith('-')) {
      for (var j = 1; j < arg.length; j++) {
        final letter = arg[j];
        final spec = byAbbr[letter];
        if (spec == null) throw FormatException('unknown option -$letter');
        if (!spec.takesValue) {
          add(spec, null);
        } else if (j + 1 < arg.length) {
          add(spec, arg.substring(j + 1));
          break;
        } else if (i + 1 < args.length) {
          add(spec, args[++i]);
        } else {
          throw FormatException('-$letter needs a value');
        }
      }
    } else if (positionals) {
      found.add(arg);
    } else {
      throw FormatException('unexpected argument', arg);
    }
  }
  return ParsedArgs._(values, found, const []);
}

/// `a, b or c`.
String _either(List<String> words) => words.length == 1
    ? words.single
    : '${words.take(words.length - 1).join(', ')} or ${words.last}';

/// The message for the unknown option `--[name]`, suggesting the closest of
/// [known]: within two edits, else the only one that starts with [name].
String _unknown(String name, Iterable<String> known) {
  String? best;
  var bestDistance = 3;
  for (final k in known) {
    final d = _distance(name, k);
    if (d < bestDistance) {
      best = k;
      bestDistance = d;
    }
  }
  if (best == null && name.isNotEmpty) {
    final starting = [
      for (final k in known)
        if (k.startsWith(name)) k
    ];
    if (starting.length == 1) best = starting.single;
  }
  return best == null
      ? 'unknown option --$name'
      : 'unknown option --$name; did you mean --$best?';
}

/// The edit distance between [a] and [b]: the fewest insertions, deletions
/// and substitutions that turn one into the other.
int _distance(String a, String b) {
  var previous = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final current = [i];
    for (var j = 1; j <= b.length; j++) {
      final substitute = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final insert = current[j - 1] + 1;
      final delete = previous[j] + 1;
      var least = substitute < insert ? substitute : insert;
      if (delete < least) least = delete;
      current.add(least);
    }
    previous = current;
  }
  return previous[b.length];
}

/// The help for [specs], one section per [OptionSpec.section] in the order
/// they first appear, each option on its own line with its help wrapped to
/// fit 80 columns.
String usageOf(List<OptionSpec> specs) {
  String left(OptionSpec s) => [
        if (s.abbr case final abbr?) '-$abbr, ' else '    ',
        '--${s.name}',
        if (s.valueName case final value?) '=$value',
      ].join();
  var width = 0;
  for (final s in specs) {
    final w = left(s).length;
    if (w > width) width = w;
  }
  final indent = 2 + width + 2;
  final sections = <String, StringBuffer>{};
  for (final s in specs) {
    final out = sections.putIfAbsent(s.section, StringBuffer.new);
    var line = '  ${left(s).padRight(width)}  ';
    for (final word in s.help.split(' ')) {
      if (line.length > indent && line.length + word.length > 80) {
        out.writeln(line.trimRight());
        line = ' ' * indent;
      }
      line += '$word ';
    }
    out.writeln(line.trimRight());
  }
  return [
    for (final entry in sections.entries) '${entry.key}\n${entry.value}',
  ].join('\n');
}
