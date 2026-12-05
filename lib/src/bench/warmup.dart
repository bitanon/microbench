part of 'bench.dart';

/// Microseconds in one warmup window for a cheap run.
const _windowMicros = 4000;

/// Quiet windows in a row, after [BenchmarkOptions.warmup], that end the
/// warmup.
const _quietWindows = 4;

/// The most warmup may take when a run keeps speeding up.
const _maxWarmupMicros = 2000000;

/// What warmup learned: how many runs it made in how many microseconds,
/// from which the batch is sized (see [BenchmarkOptions.batchSize]).
class _Warmup {
  const _Warmup(this.runs, this.micros);

  /// Runs measured during warmup.
  final int runs;

  /// Microseconds those runs took, in total.
  final int micros;
}

/// The state of one warmup, shared by [_warmUpSync] and [_warmUpAsync],
/// which differ only in whether a run is awaited.
///
/// The JIT keeps optimizing a run while it is being measured: a benchmark
/// measured on an instance that has already run elsewhere, or right after
/// another benchmark in the same process, starts slower and speeds up. A
/// fixed warmup can end in the middle of that, and the samples then drift,
/// which is what makes two runs of the same benchmark disagree by more than
/// a percent. So warmup runs in windows and ends only once the per-call time
/// has stopped improving for [_quietWindows] windows, and at least
/// [BenchmarkOptions.warmup] has passed. A run slower than one window is
/// timed a few at a time and judged per call, so a slow benchmark does not
/// warm up for seconds.
class _Warming {
  _Warming(this.minMicros) : end = minMicros + _maxWarmupMicros;

  /// The warmup time asked for by the options.
  final int minMicros;

  /// When to stop regardless of progress.
  final int end;
  var best = double.infinity;
  var quiet = 0;
  var runs = 0;
  var micros = 0;
  var first = true;

  /// How long the next window should be. The first window just times one
  /// run; after that, a window holds about four runs, so the per-call time
  /// can be compared from window to window even for a slow run.
  int get windowMicros {
    if (first) return 0;
    final fit = (best.isFinite ? best : 0.0) * 4;
    return fit > _windowMicros ? fit.ceil() : _windowMicros;
  }

  /// Records one finished window. Returns whether warmup is done.
  bool add(int start, int now, int calls) {
    if (first) {
      first = false;
      best = calls > 0 ? (now - start) / calls : double.infinity;
      runs += calls;
      micros += now - start;
      return false;
    }
    final perRun = calls == 0 ? 0.0 : (now - start) / calls;
    runs += calls;
    micros += now - start;
    if (perRun > 0 && perRun < best * (1 - _noise)) {
      best = perRun;
      quiet = 0;
    } else {
      quiet++;
    }
    return now >= end || (quiet >= _quietWindows && now >= minMicros);
  }

  _Warmup result() => _Warmup(runs, micros < 1 ? 1 : micros);
}

/// Runs the synchronous [run] in windows until the per-call time stops
/// improving, then returns how many runs it made and how long they took.
_Warmup _warmUpSync(
  Object? Function() run,
  int Function() elapsed,
  int minMicros,
) {
  final w = _Warming(minMicros);
  while (true) {
    final start = elapsed();
    var calls = 0;
    final window = w.windowMicros;
    if (window == 0) {
      _blackhole = run();
      calls = 1;
    } else {
      while (elapsed() - start < window) {
        _blackhole = run();
        calls++;
      }
    }
    if (w.add(start, elapsed(), calls)) break;
  }
  return w.result();
}

/// [_warmUpSync] for an asynchronous benchmark; each call is awaited.
Future<_Warmup> _warmUpAsync(
  Future<Object?> Function() run,
  int Function() elapsed,
  int minMicros,
) async {
  final w = _Warming(minMicros);
  while (true) {
    final start = elapsed();
    var calls = 0;
    final window = w.windowMicros;
    if (window == 0) {
      _blackhole = await run();
      calls = 1;
    } else {
      while (elapsed() - start < window) {
        _blackhole = await run();
        calls++;
      }
    }
    if (w.add(start, elapsed(), calls)) break;
  }
  return w.result();
}
