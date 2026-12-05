part of 'main.dart';

/// The usage text of [runMain].
const runMainUsage = '''
Options:
$programOptionsUsage
  -h, --help          show this help

With no arguments, options come from the MICROBENCH_ARGS environment
variable: a JSON list, or options separated by spaces.
''';

/// The define that carries arguments into programs compiled for the web,
/// where `main` gets none: a JSON list of strings, set by
/// `dart run microbench --target=js,wasm`.
const _definedArgs = String.fromEnvironment('microbench.args');

/// [args]; when empty, the arguments in [defined] (a JSON list); when that
/// is empty too, those in [environment], by default the `MICROBENCH_ARGS`
/// environment variable (a JSON list, or options separated by spaces).
List<String> effectiveArgs(
  List<String> args, [
  String defined = _definedArgs,
  String? environment,
]) {
  if (args.isNotEmpty) return args;
  if (defined.isNotEmpty) return _jsonList(defined);
  final env = (environment ?? platform.environmentArgs() ?? '').trim();
  if (env.startsWith('[')) return _jsonList(env);
  return [
    for (final a in env.split(RegExp(r'\s+')))
      if (a.isNotEmpty) a
  ];
}

List<String> _jsonList(String json) =>
    [for (final a in jsonDecode(json) as List<Object?>) '$a'];
