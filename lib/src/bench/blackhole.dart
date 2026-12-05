part of 'bench.dart';

/// Receives every benchmark result, so the compiler cannot treat the
/// benchmarked work as dead code and remove it. It is written on every run
/// and read once after measuring (see [_keepAlive]).
Object? _blackhole;

/// Reads [_blackhole] through a comparison the compiler cannot fold away,
/// so every store to it must happen.
void _keepAlive() {
  if (identical(_blackhole, _keepAlive)) {
    print(_blackhole); // coverage:ignore-line
  }
}
