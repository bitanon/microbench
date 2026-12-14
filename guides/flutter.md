# Benchmarking in a Flutter app

microbench measures Dart code: a parser, a codec, a layout calculation, a
state update. Use it to choose between implementations of such code in a
Flutter app. To measure frames, jank or rendering, use Flutter's DevTools
instead.

## Measure a profile build, not a debug build

`flutter run` builds in debug mode by default. Debug builds run on the JIT
with asserts on, so they are built for fast edits, not fast code, and
their times can rank implementations differently from what users get.
Flutter's own advice is to "measure performance in profile mode on an
actual device" ([Flutter's build modes](https://docs.flutter.dev/testing/build-modes)).
Profile builds are compiled ahead of time, like release builds, and Flutter
does not offer profile mode on emulators and simulators, whose performance
does not represent a real device.

microbench says when a run was not like a release build. A debug build's
report ends with notes such as:

```text
Note: Ran on the JIT, as debug builds do. Release builds are compiled ahead of time and can rank code differently: measure them with dart run microbench --target=aot.
```

A profile build's report has no such note.

## Code without Flutter: measure it on your computer

If the code under test does not import `package:flutter`, the quickest
check is on your development machine: put the benchmark in `benchmark/` and
run `dart run microbench`, which compiles it ahead of time, as a profile
build is. Measure on a device when the result may depend on it, such as
when its processor differs from yours: an ARM phone against an x64
desktop.

## Run a benchmark on a device

1. Add microbench as a development dependency:

   ```sh
   flutter pub add dev:microbench
   ```

2. Write an entry point outside `lib/`, such as `benchmark/main.dart`. A
   device passes no command-line arguments, so give the options in code:

   ```dart
   import 'dart:convert';

   import 'package:microbench/microbench.dart';

   final bytes = utf8.encode(
       jsonEncode({'items': List.generate(100, (i) => {'id': i})}));

   void benchmarks() {
     suite('Decode 100 items from UTF-8', () {
       benchmark('utf8 then json', () => jsonDecode(utf8.decode(bytes)));
       benchmark('fused', () => utf8.decoder.fuse(json.decoder).convert(bytes));
     });
   }

   Future<void> main() =>
       microbench(const ['--quick', '--progress=off'], benchmarks);
   ```

   Call `WidgetsFlutterBinding.ensureInitialized()` first if the code under
   test needs Flutter's services.

3. Run it in profile mode on a connected device:

   ```sh
   flutter run --profile -t benchmark/main.dart
   ```

   Each table prints to the `flutter run` console as it finishes. Use
   `--full` in place of `--quick` for numbers you will act on.

## Keep the results

`--out` and `--save` take a path on the device, which must be one the app
can write. Build it at run time, for example from the documents folder that
[path_provider](https://pub.dev/packages/path_provider) gives, and pass it
in the options:

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationDocumentsDirectory();
  await microbench(['--full', '--save=${dir.path}/run.jsonl'], benchmarks);
}
```

Copy the file to your computer, then write it as a report or compare it
with another run there:

```sh
dart run microbench report -o BENCHMARK.md run.jsonl
dart run microbench diff before.jsonl run.jsonl
```

## On the web

`flutter run --profile -d chrome` compiles the app to JavaScript, and the
report names the `js` runtime. A browser's clock can tick coarsely, and the
table warns when a cell's batches were too short for it.
