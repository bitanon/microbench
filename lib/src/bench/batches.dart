part of 'bench.dart';

/// The largest batch the loop grows to when a whole batch times as zero.
/// A run this cheap is unmeasurable anyway; the bound keeps the loop from
/// spinning for the whole time budget.
const _maxBatch = 1 << 20;

/// The fraction a per-call time must change by to count as real progress,
/// during both warmup and the exercise phase; smaller changes are clock
/// noise.
const _noise = 0.002;

/// Twice [batch], capped at [_maxBatch]. Used when a whole batch timed as
/// zero, so the next one is big enough to measure.
int growBatch(int batch) => batch * 2 < _maxBatch ? batch * 2 : _maxBatch;
