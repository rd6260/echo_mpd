import 'dart:io';
import 'dart:math';

import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/bloc/stats/stats_cubit.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'album_chart.dart';
part 'more_stats_screen.dart';

/// Listening stats from the Echo server's play history (its own scrobbles,
/// which include plays on this phone).
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<TabCubit, MainTab>(
      // Fresh numbers each time the tab is opened.
      listenWhen: (a, b) => b == MainTab.stats && a != b,
      listener: (context, _) => context.read<StatsCubit>().load(),
      child: BlocBuilder<StatsCubit, StatsState>(
        builder: (context, state) {
          final cubit = context.read<StatsCubit>();
          final stats = state.stats;
          return TabPage(
            title: 'Scrobbles',
            subtitle: _subtitle(state),
            onRefresh: cubit.load,
            actions: [
              if (state.supported)
                _SourceToggle(source: state.source, onChanged: cubit.setSource),
            ],
            slivers: [
              if (!state.supported)
                const SliverMessage(
                  icon: Icons.insights_rounded,
                  message: 'Stats come from the Echo server\'s play history',
                )
              else ...[
                SliverToBoxAdapter(
                  child: _RangePicker(
                    state: state,
                    onChanged: cubit.setRange,
                    onCustom: () => _pickDates(context, state),
                  ),
                ),
                if (stats != null && state.status == StatsStatus.ready)
                  ..._content(context, state, stats)
                else if (state.status == StatsStatus.failure)
                  SliverMessage(
                    icon: Icons.cloud_off_rounded,
                    message: state.error ?? 'Couldn\'t load the stats',
                    action: TextButton(
                      onPressed: cubit.load,
                      child: const Text('Retry'),
                    ),
                  )
                else
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickDates(BuildContext context, StatsState state) async {
    final cubit = context.read<StatsCubit>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final from = state.customFrom;
    final to = state.customTo;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2002),
      lastDate: today,
      initialDateRange: from != null && to != null
          ? DateTimeRange(
              start: from,
              end: DateTime(to.year, to.month, to.day - 1),
            )
          : DateTimeRange(
              start: DateTime(now.year, now.month, now.day - 6),
              end: today,
            ),
      helpText: 'Scrobbles from … to',
      saveText: 'Show',
    );
    if (picked != null) cubit.setCustom(picked.start, picked.end);
  }

  String? _subtitle(StatsState state) {
    if (!state.supported) return null;
    if (state.cached) return 'Saved copy · the server is offline';
    final first = state.stats?.firstPlayedAt;
    if (first == null) return null;
    return state.source == StatsSource.lastfm
        ? 'Scrobbling since ${_date(first)}'
        : 'Plays since ${_date(first)}';
  }

  List<Widget> _content(
    BuildContext context,
    StatsState state,
    ScrobbleStats stats,
  ) {
    final songs = {
      for (final s in context.read<LibraryBloc>().state.songs)
        if (s.echoId != null) s.echoId!: s,
    };
    Track? track(StatsEntry e) => e.trackId == null ? null : songs[e.trackId];
    final queue = context.read<QueueBloc>();
    final library = context.read<LibraryBloc>().state;
    void play(int? trackId) {
      final t = trackId == null ? null : songs[trackId];
      if (t != null) queue.add(SongPlayedNow(t));
    }

    final recent = [
      if (stats.recent.isNotEmpty) ...[
        const _Heading('Recently played'),
        _RecentList(
          plays: stats.recent,
          art: (p) => p.trackId == null ? null : songs[p.trackId],
          onTap: (p) => play(p.trackId),
        ),
      ],
    ];
    if (stats.plays == 0) {
      return [
        if (recent.isEmpty)
          const SliverMessage(
            icon: Icons.insights_rounded,
            message: 'No plays in this period yet',
          )
        else ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Text(
                'No plays in this period yet',
                style: TextStyle(color: Colors.white54, fontSize: 14),
              ),
            ),
          ),
          ...recent,
        ],
      ];
    }
    final cubit = context.read<StatsCubit>();
    final singleDay =
        _Window.of(state, stats.days.map((d) => d.day)).bucket == _Bucket.hour;
    // Last.fm has no durations; older servers send no time per hour.
    final hoursListened = stats.hoursListened;
    final canTime = (stats.listened ?? Duration.zero) > Duration.zero;
    final canHoursTime = canTime && hoursListened != null;
    // A single day's activity is by hour.
    final activityTime =
        state.activityTime && (singleDay ? canHoursTime : canTime);
    final hoursTime = state.hoursTime && canHoursTime;
    List<int> hours(bool time) =>
        time ? [for (final h in hoursListened!) h.inMinutes] : stats.hours;
    Widget toggle(bool show, bool time, ValueChanged<bool> onChanged) => show
        ? _Segmented<bool>(
            values: const [false, true],
            selected: time,
            label: (t) => t ? 'Time' : 'Plays',
            onChanged: onChanged,
          )
        : const SizedBox.shrink();

    return [
      SliverToBoxAdapter(child: _Summary(stats: stats)),
      _ToggleHeading(
        'Activity',
        toggle(
          singleDay ? canHoursTime : canTime,
          activityTime,
          cubit.setActivityTime,
        ),
      ),
      SliverToBoxAdapter(
        child: _Card(
          child: _ActivityChart(
            state: state,
            days: {
              for (final d in stats.days)
                d.day: activityTime ? d.listened.inMinutes : d.plays,
            },
            hours: hours(activityTime),
            format: activityTime ? _minutes : _compact,
            unit: activityTime ? 'listening' : 'plays',
          ),
        ),
      ),
      // A single day's activity already is by hour; Last.fm's long ranges
      // have no hours.
      if (!singleDay && stats.hours.any((h) => h > 0)) ...[
        _ToggleHeading(
          'Time of day',
          toggle(canHoursTime, hoursTime, cubit.setHoursTime),
        ),
        SliverToBoxAdapter(
          child: _Card(
            child: _HoursChart(
              hours: hours(hoursTime),
              format: hoursTime ? _minutes : _compact,
              unit: hoursTime ? 'listening' : 'plays',
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: _MoreStatsButton(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MoreStatsScreen(state: state),
            ),
          ),
        ),
      ),
      ...recent,
      SliverToBoxAdapter(
        child: _TopHeader(top: state.top, onChanged: cubit.setTop),
      ),
      switch (state.top) {
        TopKind.songs => _TopList(
          key: const ValueKey(TopKind.songs),
          entries: stats.topTracks,
          art: track,
          onTap: (e) => play(e.trackId),
        ),
        TopKind.artists => _TopList(
          key: const ValueKey(TopKind.artists),
          entries: stats.topArtists,
          art: track,
          round: true,
          onTap: (e) => AppNavigator.artist(context, e.name),
        ),
        TopKind.albums => _TopList(
          key: const ValueKey(TopKind.albums),
          entries: stats.topAlbums,
          art: track,
          onTap: (e) {
            final t = track(e);
            final album = t == null ? null : library.albumForSong(t);
            if (album != null) AppNavigator.album(context, album);
          },
        ),
      },
    ];
  }
}

String _date(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _duration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h >= 100) return '$h h';
  if (h > 0) return '$h h $m min';
  return '$m min';
}

String _count(int n) {
  final s = '$n';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

class _RangePicker extends StatelessWidget {
  const _RangePicker({
    required this.state,
    required this.onChanged,
    required this.onCustom,
  });

  final StatsState state;
  final ValueChanged<StatsRange> onChanged;

  /// Asks for the dates (each time Custom is tapped).
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final range = state.range;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
      child: Row(
        children: [
          for (final r in StatsRange.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: r == StatsRange.custom
                    ? Icon(
                        Icons.date_range_rounded,
                        size: 16,
                        color: r == range ? Colors.white : Colors.white70,
                      )
                    : null,
                label: Text(
                  r == StatsRange.custom && r == range
                      ? _customLabel(state)
                      : r.label,
                ),
                selected: r == range,
                onSelected: (_) =>
                    r == StatsRange.custom ? onCustom() : onChanged(r),
                showCheckmark: false,
                selectedColor: AppColors.primary,
                backgroundColor: AppColors.surfaceHigh,
                side: BorderSide.none,
                labelStyle: TextStyle(
                  color: r == range ? Colors.white : Colors.white70,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "3 Nov – 5 Dec", with years when they differ from this one.
String _customLabel(StatsState state) {
  final from = state.customFrom;
  final to = state.customTo;
  if (from == null || to == null) return 'Custom';
  final last = DateTime(to.year, to.month, to.day - 1);
  final year = DateTime.now().year;
  String d(DateTime x) =>
      '${x.day} ${_monthName(x.month)}${x.year != year ? ' ${x.year}' : ''}';
  return from == last ? d(from) : '${d(from)} – ${d(last)}';
}

/// What the period is, in words.
String _periodLabel(StatsState state) => switch (state.range) {
  StatsRange.today => 'Today',
  StatsRange.week => 'Last 7 days',
  StatsRange.month => 'Last 30 days',
  StatsRange.threeMonths => 'Last 3 months',
  StatsRange.year => 'Last 12 months',
  StatsRange.all => 'All time',
  StatsRange.custom => _customLabel(state),
};

class _MoreStatsButton extends StatelessWidget {
  const _MoreStatsButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Material(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.auto_graph_rounded, color: AppColors.primary),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'More stats',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Listening time, streaks, busiest hour, decades …',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: Colors.white54),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.stats});
  final ScrobbleStats stats;

  @override
  Widget build(BuildContext context) {
    Widget tile(String value, String label, IconData icon) => Expanded(
      child: _Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              tile(_count(stats.plays), 'plays', Icons.play_arrow_rounded),
              if (stats.listened case final listened?) ...[
                const SizedBox(width: 10),
                tile(_duration(listened), 'listening', Icons.schedule_rounded),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              tile(_count(stats.tracks), 'songs', Icons.music_note_rounded),
              const SizedBox(width: 10),
              tile(_count(stats.artists), 'artists', Icons.person_rounded),
              const SizedBox(width: 10),
              tile(_count(stats.albums), 'albums', Icons.album_rounded),
            ],
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.child,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final Widget child;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

/// A count, short: 940, 1.2k, 18k.
String _compact(int v) {
  if (v < 1000) return '$v';
  if (v < 10000) {
    final k = (v / 100).round() / 10;
    return '${k == k.roundToDouble() ? k.toInt() : k}k';
  }
  return '${(v / 1000).round()}k';
}

/// Minutes, short: 45m, 2.5h, 12h.
String _minutes(int m) {
  if (m < 60) return '${m}m';
  final h = m / 60;
  if (h < 10) {
    final r = (h * 10).round() / 10;
    return '${r == r.roundToDouble() ? r.toInt() : r}h';
  }
  return '${h.round()}h';
}

/// Vertical bars, each with its value on top and some with a label under.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.values,
    required this.label,
    this.height = 110,
    this.format = _compact,
    this.unit = 'plays',
  });

  final List<int> values;

  /// Label under bar i, or null for none.
  final String? Function(int i) label;
  final double height;

  /// The value written on top of a bar.
  final String Function(int) format;

  /// For the long-press tooltip.
  final String unit;

  static const _valueHeight = 13.0;

  @override
  Widget build(BuildContext context) {
    final top = values.fold(0, max);
    final gap = values.length > 40 ? 1.0 : 3.0;
    final barSpace = height - _valueHeight - 2;
    // Values only where they can be read.
    final showValues = values.length <= 40;
    return Column(
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final v in values)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap / 2),
                    child: Tooltip(
                      message: '${format(v)} $unit',
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (showValues && v > 0)
                            SizedBox(
                              height: _valueHeight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  format(v),
                                  style: TextStyle(
                                    color: v == top
                                        ? Colors.white
                                        : Colors.white60,
                                    fontSize: values.length > 14 ? 8 : 10,
                                    fontWeight: v == top
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 2),
                          Container(
                            height: top == 0 ? 2 : max(2, barSpace * v / top),
                            decoration: BoxDecoration(
                              color: v == 0
                                  ? Colors.white12
                                  : AppColors.primary.withValues(
                                      alpha: 0.45 + 0.55 * v / top,
                                    ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // Labels centred under their bars, free to be wider than a bar.
        LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth / values.length;
            return SizedBox(
              height: 14,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < values.length; i++)
                    if (label(i) case final text?)
                      Positioned(
                        left: w * i + w / 2 - 24,
                        width: 48,
                        top: 0,
                        child: Text(
                          text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 10,
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// What one bar of the activity chart covers.
enum _Bucket { hour, day, week, month, year }

/// The days an activity chart spans, and its bars.
class _Window {
  const _Window(this.first, this.last, this.bucket);

  /// Local midnights, both included.
  final DateTime first;
  final DateTime last;
  final _Bucket bucket;

  /// All time starts at the first day with plays ([days]).
  factory _Window.of(StatsState state, Iterable<DateTime> days) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final to = state.to;
    final last = to == null ? today : DateTime(to.year, to.month, to.day - 1);
    final from = state.from(now);
    final first =
        from ??
        (days.isEmpty ? last : days.reduce((a, b) => a.isBefore(b) ? a : b));
    final span =
        DateTime.utc(
          last.year,
          last.month,
          last.day,
        ).difference(DateTime.utc(first.year, first.month, first.day)).inDays +
        1;
    final bucket = switch (state.range) {
      StatsRange.today => _Bucket.hour,
      StatsRange.week || StatsRange.month => _Bucket.day,
      StatsRange.threeMonths => _Bucket.week,
      StatsRange.year => _Bucket.month,
      StatsRange.all || StatsRange.custom =>
        span <= 1
            ? _Bucket.hour
            : span <= 45 && state.range == StatsRange.custom
            ? _Bucket.day
            : span <= 182 && state.range == StatsRange.custom
            ? _Bucket.week
            : span > 36 * 31
            ? _Bucket.year
            : _Bucket.month,
    };
    return _Window(first, last, bucket);
  }
}

/// Values per hour (a single day), day, week (from the start of the period,
/// as the server counts them), month or year.
class _ActivityChart extends StatelessWidget {
  const _ActivityChart({
    required this.state,
    required this.days,
    required this.hours,
    this.format = _compact,
    this.unit = 'plays',
  });

  final StatsState state;

  /// The value of each local day.
  final Map<DateTime, int> days;

  /// The value of each hour, for a single day.
  final List<int> hours;
  final String Function(int) format;
  final String unit;

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _months = 'JFMAMJJASOND';

  @override
  Widget build(BuildContext context) {
    final w = _Window.of(state, days.keys);
    Widget bars(List<int> values, String? Function(int) label) =>
        _Bars(values: values, label: label, format: format, unit: unit);
    int sum(bool Function(DateTime) inBar) => days.entries
        .where((e) => inBar(e.key))
        .fold(0, (total, e) => total + e.value);

    switch (w.bucket) {
      case _Bucket.hour:
        return bars(
          List.generate(24, (h) => h < hours.length ? hours[h] : 0),
          (h) => h % 6 == 0 ? '$h:00' : null,
        );

      case _Bucket.day:
        final list = [
          for (
            var d = w.first;
            !d.isAfter(w.last);
            d = DateTime(d.year, d.month, d.day + 1)
          )
            d,
        ];
        final n = list.length;
        final every = n <= 31 ? 7 : (n / 5).ceil();
        return bars([for (final d in list) days[d] ?? 0], (i) {
          final d = list[i];
          if (n <= 7) return _weekdays[d.weekday - 1];
          if ((n - 1 - i) % every != 0) return null;
          return n <= 31 ? '${d.day}' : '${d.day} ${_monthName(d.month)}';
        });

      case _Bucket.week:
        final starts = [
          for (
            var d = w.first;
            !d.isAfter(w.last);
            d = DateTime(d.year, d.month, d.day + 7)
          )
            d,
        ];
        final every = (starts.length / 4).ceil().clamp(1, 4);
        return bars(
          [
            for (final s in starts)
              sum(
                (d) =>
                    !d.isBefore(s) &&
                    d.isBefore(DateTime(s.year, s.month, s.day + 7)),
              ),
          ],
          (i) => (starts.length - 1 - i) % every != 0
              ? null
              : '${starts[i].day} ${_monthName(starts[i].month)}',
        );

      case _Bucket.month:
        final months = [
          for (
            var m = DateTime(w.first.year, w.first.month);
            !m.isAfter(w.last);
            m = DateTime(m.year, m.month + 1)
          )
            m,
        ];
        final every = (months.length / 12).ceil();
        return bars(
          [
            for (final m in months)
              sum((d) => d.year == m.year && d.month == m.month),
          ],
          (i) => (months.length - 1 - i) % every != 0
              ? null
              : _months[months[i].month - 1],
        );

      case _Bucket.year:
        final years = [for (var y = w.first.year; y <= w.last.year; y++) y];
        return bars([
          for (final y in years) sum((d) => d.year == y),
        ], (i) => "'${'${years[i] % 100}'.padLeft(2, '0')}");
    }
  }
}

String _monthName(int m) => const [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
][m - 1];

class _HoursChart extends StatelessWidget {
  const _HoursChart({
    required this.hours,
    this.format = _compact,
    this.unit = 'plays',
  });
  final List<int> hours;
  final String Function(int) format;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final values = List.generate(24, (h) => h < hours.length ? hours[h] : 0);
    return _Bars(
      values: values,
      height: 80,
      format: format,
      unit: unit,
      label: (h) => h % 6 == 0 ? '$h:00' : null,
    );
  }
}

class _TopList extends StatelessWidget {
  const _TopList({
    super.key,
    required this.entries,
    required this.art,
    required this.onTap,
    this.round = false,
  });

  final List<StatsEntry> entries;
  final Track? Function(StatsEntry) art;
  final void Function(StatsEntry) onTap;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final top = entries.isEmpty ? 1 : entries.first.plays;
    return SliverList.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        return InkWell(
          onTap: () => onTap(e),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      color: i < 3 ? AppColors.primary : Colors.white38,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(round ? 22 : 6),
                    child: AlbumArt(song: art(e), size: 44, borderRadius: 0),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                      if (e.subtitle case final sub? when sub.isNotEmpty)
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: e.plays / top,
                          minHeight: 3,
                          color: AppColors.primary.withValues(alpha: 0.7),
                          backgroundColor: Colors.white10,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _count(e.plays),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      e.plays == 1 ? 'play' : 'plays',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Echo | Last.fm switch in the header.
class _SourceToggle extends StatelessWidget {
  const _SourceToggle({required this.source, required this.onChanged});

  final StatsSource source;
  final ValueChanged<StatsSource> onChanged;

  @override
  Widget build(BuildContext context) => _Segmented<StatsSource>(
    values: StatsSource.values,
    selected: source,
    label: (s) => s.label,
    onChanged: onChanged,
  );
}

/// "Top" with Songs | Artists | Albums tabs.
class _TopHeader extends StatelessWidget {
  const _TopHeader({required this.top, required this.onChanged});

  final TopKind top;
  final ValueChanged<TopKind> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 16, 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'TOP',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ),
          _Segmented<TopKind>(
            values: TopKind.values,
            selected: top,
            label: (k) => k.label,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// A row of pill buttons, one selected.
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in values)
            GestureDetector(
              onTap: () => onChanged(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: v == selected ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  label(v),
                  style: TextStyle(
                    color: v == selected ? Colors.white : Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The latest plays: cover, title, artist and when.
class _RecentList extends StatelessWidget {
  const _RecentList({
    required this.plays,
    required this.art,
    required this.onTap,
  });

  final List<RecentPlay> plays;
  final Track? Function(RecentPlay) art;
  final void Function(RecentPlay) onTap;

  static String _when(DateTime? at) {
    if (at == null) return 'Now';
    final ago = DateTime.now().difference(at);
    if (ago.inMinutes < 1) return 'Just now';
    if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
    if (ago.inHours < 24) return '${ago.inHours} h ago';
    if (ago.inDays == 1) return 'Yesterday';
    if (ago.inDays < 7) return '${ago.inDays} days ago';
    return _date(at);
  }

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
      itemCount: plays.length,
      itemBuilder: (context, i) {
        final p = plays[i];
        final now = p.playedAt == null;
        return InkWell(
          onTap: () => onTap(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: AlbumArt(song: art(p), size: 44, borderRadius: 0),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        p.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (now)
                  const Icon(
                    Icons.graphic_eq_rounded,
                    color: AppColors.primary,
                    size: 16,
                  ),
                const SizedBox(width: 4),
                Text(
                  _when(p.playedAt),
                  style: TextStyle(
                    color: now ? AppColors.primary : Colors.white38,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
