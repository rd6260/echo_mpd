import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum StatsRange {
  today('Today', 'today'),
  week('Week', 'week'),
  month('Month', 'month'),
  threeMonths('3 months', 'three_months'),
  year('Year', 'year'),
  all('All time', 'all'),
  custom('Custom', 'custom');

  const StatsRange(this.label, this.serverName);
  final String label;

  /// As the server's Last.fm stats spell it.
  final String serverName;

  /// Start of the range, on a local midnight: today; the last 7, 30 or 90
  /// days including today; this month and the 11 before it; or everything.
  DateTime? from(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      StatsRange.today => today,
      StatsRange.week => DateTime(now.year, now.month, now.day - 6),
      StatsRange.month => DateTime(now.year, now.month, now.day - 29),
      StatsRange.threeMonths => DateTime(now.year, now.month, now.day - 89),
      StatsRange.year => DateTime(now.year, now.month - 11),
      StatsRange.all || StatsRange.custom => null,
    };
  }
}

/// Whose play history to count.
enum StatsSource {
  echo('Echo'),
  lastfm('Last.fm');

  const StatsSource(this.label);
  final String label;
}

enum StatsStatus { loading, ready, failure }

/// Which top list the Top section shows.
enum TopKind {
  songs('Songs'),
  artists('Artists'),
  albums('Albums');

  const TopKind(this.label);
  final String label;
}

class StatsState extends Equatable {
  const StatsState({
    this.range = StatsRange.week,
    this.source = StatsSource.echo,
    this.top = TopKind.songs,
    this.activityTime = false,
    this.hoursTime = false,
    this.status = StatsStatus.loading,
    this.stats,
    this.cached = false,
    this.error,
    this.supported = true,
    this.customFrom,
    this.customTo,
  });

  final StatsRange range;
  final StatsSource source;
  final TopKind top;

  /// The activity chart shows listening time instead of plays.
  final bool activityTime;

  /// The time-of-day chart shows listening time instead of plays.
  final bool hoursTime;
  final StatsStatus status;
  final ScrobbleStats? stats;

  /// [stats] is the copy saved on the phone (the server is unreachable).
  final bool cached;
  final String? error;

  /// False for MPD servers, which keep no play history.
  final bool supported;

  /// The custom range: from a local midnight to the next midnight after
  /// the last day (exclusive).
  final DateTime? customFrom;
  final DateTime? customTo;

  /// Start of the counted period (null: from the first play).
  DateTime? from(DateTime now) =>
      range == StatsRange.custom ? customFrom : range.from(now);

  /// End of the counted period, exclusive (null: now).
  DateTime? get to => range == StatsRange.custom ? customTo : null;

  StatsState copyWith({
    StatsRange? range,
    StatsSource? source,
    TopKind? top,
    bool? activityTime,
    bool? hoursTime,
    StatsStatus? status,
    ScrobbleStats? Function()? stats,
    bool? cached,
    String? Function()? error,
    bool? supported,
    DateTime? customFrom,
    DateTime? customTo,
  }) => StatsState(
    range: range ?? this.range,
    source: source ?? this.source,
    top: top ?? this.top,
    activityTime: activityTime ?? this.activityTime,
    hoursTime: hoursTime ?? this.hoursTime,
    status: status ?? this.status,
    stats: stats != null ? stats() : this.stats,
    cached: cached ?? this.cached,
    error: error != null ? error() : this.error,
    supported: supported ?? this.supported,
    customFrom: customFrom ?? this.customFrom,
    customTo: customTo ?? this.customTo,
  );

  @override
  List<Object?> get props => [
    range,
    source,
    top,
    activityTime,
    hoursTime,
    status,
    stats,
    cached,
    error,
    supported,
    customFrom,
    customTo,
  ];
}

/// Listening stats from the Echo server's play history.
class StatsCubit extends Cubit<StatsState> {
  StatsCubit({required BackendRouter backend})
    : _backend = backend,
      super(const StatsState()) {
    _connSub = backend.connectionStatusStream.listen((s) {
      if (s == BackendConnectionStatus.connected) load();
    });
    _storeSub;
    load();
  }

  final BackendRouter _backend;
  late final StreamSubscription<BackendConnectionStatus> _connSub;
  late final StreamSubscription<void> _storeSub = _backend.storeChanges.listen(
    (_) => load(),
  );
  int _request = 0;

  void setRange(StatsRange range) {
    if (range == state.range) return;
    emit(state.copyWith(range: range, status: StatsStatus.loading));
    load();
  }

  /// Counts the days [first] to [last], both included.
  void setCustom(DateTime first, DateTime last) {
    emit(
      state.copyWith(
        range: StatsRange.custom,
        customFrom: DateTime(first.year, first.month, first.day),
        customTo: DateTime(last.year, last.month, last.day + 1),
        status: StatsStatus.loading,
      ),
    );
    load();
  }

  void setTop(TopKind top) => emit(state.copyWith(top: top));

  void setActivityTime(bool time) => emit(state.copyWith(activityTime: time));

  void setHoursTime(bool time) => emit(state.copyWith(hoursTime: time));

  void setSource(StatsSource source) {
    if (source == state.source) return;
    emit(state.copyWith(source: source, status: StatsStatus.loading));
    load();
  }

  Future<void> load() async {
    final supported = _backend.kind == BackendKind.echo;
    if (!supported) {
      emit(state.copyWith(supported: false, status: StatsStatus.ready));
      return;
    }
    final request = ++_request;
    final range = state.range;
    final source = state.source;
    final now = DateTime.now();
    if (!state.supported) emit(state.copyWith(supported: true));
    try {
      final (stats, :cached) = await _backend.scrobbleStats(
        range.serverName,
        from: state.from(now),
        to: state.to,
        lastfm: source == StatsSource.lastfm,
      );
      if (request != _request || isClosed) return;
      emit(
        state.copyWith(
          status: StatsStatus.ready,
          stats: () => stats,
          cached: cached,
          error: () => null,
          supported: true,
        ),
      );
    } on BackendException catch (e) {
      if (request != _request || isClosed) return;
      emit(
        state.copyWith(
          status: StatsStatus.failure,
          stats: () => null,
          error: () => e.message,
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _connSub.cancel();
    _storeSub.cancel();
    return super.close();
  }
}
