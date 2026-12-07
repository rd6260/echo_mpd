part of 'stats_screen.dart';

/// Listening habits over the period chosen on the Scrobbles tab: time,
/// streaks, sessions, the busiest hour, days of the week, decades, genres.
class MoreStatsScreen extends StatefulWidget {
  const MoreStatsScreen({super.key, required this.state});

  /// The Scrobbles tab's period and source when it was opened.
  final StatsState state;

  @override
  State<MoreStatsScreen> createState() => _MoreStatsScreenState();
}

class _MoreStatsScreenState extends State<MoreStatsScreen> {
  late Future<(StatsDetails, {bool cached})> _details = _load();

  /// Charts show listening time instead of plays.
  bool _activityTime = false;
  bool _hoursTime = false;

  StatsState get _s => widget.state;
  bool get _lastfm => _s.source == StatsSource.lastfm;

  Future<(StatsDetails, {bool cached})> _load() =>
      context.read<BackendRouter>().statsDetails(
        _s.range.serverName,
        from: _s.from(DateTime.now()),
        to: _s.to,
        lastfm: _lastfm,
      );

  /// Bumped on every reload, so the album chart loads again too.
  int _generation = 0;

  void _reload() => setState(() {
    _details = _load();
    _generation++;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('More stats'),
            Text(
              '${_periodLabel(_s)} · ${_s.source.label}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
      body: FutureBuilder(
        future: _details,
        builder: (context, snap) {
          if (snap.hasError) {
            final e = snap.error;
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.white38),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      e is BackendException
                          ? e.message
                          : 'Couldn\'t load the stats',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  TextButton(onPressed: _reload, child: const Text('Retry')),
                ],
              ),
            );
          }
          final data = snap.data;
          if (data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (_lastfm) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Fetching your scrobbles from Last.fm …',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ],
                ],
              ),
            );
          }
          final (d, :cached) = data;
          if (d.plays == 0) {
            return const Center(
              child: Text(
                'No plays in this period',
                style: TextStyle(color: Colors.white54),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _details;
            },
            child: CustomScrollView(slivers: _content(d, cached)),
          );
        },
      ),
    );
  }

  List<Widget> _content(StatsDetails d, bool cached) {
    final timed = d.timedPlays > 0;
    Widget toggle(bool time, ValueChanged<bool> onChanged) => timed
        ? _Segmented<bool>(
            values: const [false, true],
            selected: time,
            label: (t) => t ? 'Time' : 'Plays',
            onChanged: onChanged,
          )
        : const SizedBox.shrink();
    final singleDay =
        _Window.of(_s, d.days.map((x) => x.day)).bucket == _Bucket.hour;

    return [
      if (cached)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(
              'Saved copy · the server is offline',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
        ),
      SliverToBoxAdapter(child: _Hero(d: d)),
      SliverToBoxAdapter(
        child: _Highlights(d: d, lastfm: _lastfm),
      ),

      _ToggleHeading(
        'Activity',
        toggle(_activityTime, (v) {
          setState(() => _activityTime = v);
        }),
      ),
      SliverToBoxAdapter(
        child: _Card(
          child: _ActivityChart(
            state: _s,
            days: {
              for (final x in d.days)
                x.day: _activityTime ? x.listened.inMinutes : x.plays,
            },
            hours: [
              for (final h in d.hours)
                _activityTime ? h.listened.inMinutes : h.plays,
            ],
            format: _activityTime ? _minutes : _compact,
            unit: _activityTime ? 'listening' : 'plays',
          ),
        ),
      ),
      if (!singleDay) ...[
        _ToggleHeading(
          'Time of day',
          toggle(_hoursTime, (v) {
            setState(() => _hoursTime = v);
          }),
        ),
        SliverToBoxAdapter(
          child: _Card(
            child: _HoursChart(
              hours: [
                for (final h in d.hours)
                  _hoursTime ? h.listened.inMinutes : h.plays,
              ],
              format: _hoursTime ? _minutes : _compact,
              unit: _hoursTime ? 'listening' : 'plays',
            ),
          ),
        ),
      ],

      const _Heading('Album chart'),
      SliverToBoxAdapter(
        child: _AlbumChartSection(state: _s, generation: _generation),
      ),

      const _Heading('Busiest hour'),
      SliverToBoxAdapter(
        child: _Card(
          child: _HourClock(hours: [for (final h in d.hours) h.plays]),
        ),
      ),

      if (!singleDay) ...[
        const _Heading('Days of the week'),
        SliverToBoxAdapter(
          child: _Card(child: _Weekdays(d: d)),
        ),
      ],

      if (d.decades.isNotEmpty) ...[
        const _Heading('Music by decade'),
        SliverToBoxAdapter(
          child: _Card(
            child: _Shares(
              rows: [for (final x in d.decades) ('${x.decade}s', x.plays)],
              note: _lastfm
                  ? 'From the songs found in your library with a release year'
                  : 'From the songs with a release year',
            ),
          ),
        ),
      ],

      if (d.genres.isNotEmpty) ...[
        const _Heading('Top genres'),
        SliverToBoxAdapter(
          child: _Card(
            child: _Shares(
              rows: [for (final g in d.genres.take(8)) (g.name, g.plays)],
              total: d.plays,
            ),
          ),
        ),
      ],

      if (d.sources.length > 1) ...[
        const _Heading('Where you listened'),
        SliverToBoxAdapter(
          child: _Card(
            child: _Shares(
              rows: [for (final x in d.sources) (_sourceName(x.name), x.plays)],
              total: d.plays,
            ),
          ),
        ),
      ],

      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Text(
            [
              if (d.partial)
                'Counted from the latest ${_count(d.days.fold(0, (n, x) => n + x.plays))} of '
                    '${_count(d.plays)} scrobbles (Last.fm sends a limited number).',
              if (_lastfm && d.timedPlays < d.plays)
                'Listening time counts the ${_count(d.timedPlays)} plays found in your '
                    'library; Last.fm doesn\'t keep song lengths.',
              'A session is plays with less than 20 minutes between them.',
            ].join('\n'),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ),
      ),
    ];
  }
}

String _sourceName(String s) => switch (s) {
  'daemon' => 'Echo server',
  'echo-android' => 'Phone',
  _ => s,
};

String _shortDate(DateTime d) {
  final year = d.year != DateTime.now().year ? ' ${d.year}' : '';
  return '${d.day} ${_monthName(d.month)}$year';
}

String _clock(Duration d) =>
    '${d.inMinutes}:${'${d.inSeconds % 60}'.padLeft(2, '0')}';

String _hm(DateTime t) => '${t.hour}:${'${t.minute}'.padLeft(2, '0')}';

const _weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
  'Saturday', 'Sunday',
];

/// A heading with a control on the right.
class _ToggleHeading extends StatelessWidget {
  const _ToggleHeading(this.text, this.trailing);
  final String text;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
        child: Row(
          children: [
            Expanded(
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
            trailing,
          ],
        ),
      ),
    );
  }
}

/// Total listening time, and what it amounts to.
class _Hero extends StatelessWidget {
  const _Hero({required this.d});
  final StatsDetails d;

  @override
  Widget build(BuildContext context) {
    final timed = d.timedPlays > 0;
    final hours = d.listened.inMinutes / 60;
    final share = d.daysInRange == 0 ? 0.0 : 100 * hours / (d.daysInRange * 24);
    final facts = [
      if (timed && hours >= 2)
        '≈ ${(hours / 2).toStringAsFixed(hours < 20 ? 1 : 0)} films back to back',
      if (timed && share >= 0.1)
        '${share.toStringAsFixed(share < 10 ? 1 : 0)}% of every hour in this period',
      if (d.daysInRange > 1)
        '${(d.plays / d.daysInRange).toStringAsFixed(1)} songs a day on average',
    ];
    return _Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.headphones_rounded, color: AppColors.primary),
          const SizedBox(height: 8),
          Text(
            timed ? _duration(d.listened) : '${_count(d.plays)} plays',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            timed
                ? 'of listening · ${_count(d.plays)} plays'
                : 'in this period',
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final f in facts)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 13,
                      color: Colors.white38,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Two columns of small facts.
class _Highlights extends StatelessWidget {
  const _Highlights({required this.d, required this.lastfm});
  final StatsDetails d;
  final bool lastfm;

  @override
  Widget build(BuildContext context) {
    final streak = d.longestStreak;
    final session = d.longestSession;
    final repeat = d.repeat;
    final busiest = d.busiestDay;
    final longest = d.longestTrack;
    final tiles = <Widget>[
      _Fact(
        icon: Icons.event_available_rounded,
        value: '${d.activeDays} of ${d.daysInRange}',
        label: 'days with music',
        note: d.daysInRange > 0
            ? '${(100 * d.activeDays / d.daysInRange).round()}% of the days'
            : null,
      ),
      _Fact(
        icon: Icons.local_fire_department_rounded,
        value: '${d.currentStreak} ${d.currentStreak == 1 ? 'day' : 'days'}',
        label: 'current streak',
        note: streak == null
            ? null
            : 'Longest: ${streak.days} '
                  '(${_shortDate(streak.start)}'
                  '${streak.days > 1 ? ' – ${_shortDate(streak.end)}' : ''})',
      ),
      if (busiest != null)
        _Fact(
          icon: Icons.whatshot_rounded,
          value: _shortDate(busiest.day),
          label: 'busiest day',
          note:
              '${busiest.plays} plays'
              '${busiest.listened > Duration.zero ? ' · ${_duration(busiest.listened)}' : ''}',
        ),
      _Fact(
        icon: Icons.timelapse_rounded,
        value: _count(d.sessions),
        label: d.sessions == 1 ? 'session' : 'sessions',
        note: session == null
            ? null
            : 'Longest: ${_duration(session.end.difference(session.start))}, '
                  '${session.plays} songs (${_shortDate(session.start)}, '
                  '${_hm(session.start)})',
      ),
      if (repeat != null)
        _Fact(
          icon: Icons.repeat_one_rounded,
          value: repeat.title,
          label: 'on repeat',
          note:
              '${repeat.plays}× on ${_shortDate(repeat.day)} · ${repeat.artist}',
        ),
      _Fact(
        icon: Icons.shuffle_rounded,
        value: '${_count(d.uniqueTracks)} songs',
        label: 'different songs',
        note:
            '${_count(d.uniqueArtists)} artists · '
            '${(100 * d.uniqueTracks / max(1, d.plays)).round()}% variety',
      ),
      if (d.newTracks != null)
        _Fact(
          icon: Icons.fiber_new_rounded,
          value: '${_count(d.newTracks!)} songs',
          label: 'heard for the first time',
          note: '${_count(d.newArtists ?? 0)} new artists',
        ),
      if (d.libraryTotal case final total? when total > 0)
        _Fact(
          icon: Icons.library_music_rounded,
          value:
              '${(100 * (d.libraryPlayed ?? 0) / total).toStringAsFixed(1)}%',
          label: 'of your library explored',
          note: '${_count(d.libraryPlayed ?? 0)} of ${_count(total)} songs',
        ),
      if (d.avgTrack case final avg?)
        _Fact(
          icon: Icons.straighten_rounded,
          value: _clock(avg),
          label: 'average song',
          note: longest == null
              ? null
              : 'Longest: ${longest.title} (${_clock(longest.length)})',
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: tiles[i]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: i + 1 < tiles.length
                          ? tiles[i + 1]
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.value,
    required this.label,
    this.note,
  });

  final IconData icon;
  final String value;
  final String label;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return _Card(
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
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          if (note case final note?) ...[
            const SizedBox(height: 6),
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

/// A 24-hour clock with a spoke per hour, as long as its plays.
class _HourClock extends StatelessWidget {
  const _HourClock({required this.hours});
  final List<int> hours;

  /// Which part of the day has the most plays.
  static (String, String) _persona(List<int> h) {
    int sum(Iterable<int> hs) => hs.fold(0, (n, i) => n + h[i]);
    final parts = [
      (
        sum([22, 23, 0, 1, 2, 3, 4]),
        'Night owl',
        'Most of your listening happens after 10 pm',
      ),
      (sum([5, 6, 7, 8, 9]), 'Early bird', 'You start the day with music'),
      (
        sum([10, 11, 12, 13, 14, 15, 16]),
        'Daytime listener',
        'Music keeps you company through the day',
      ),
      (
        sum([17, 18, 19, 20, 21]),
        'Evening listener',
        'You unwind with music in the evening',
      ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return (parts.first.$2, parts.first.$3);
  }

  @override
  Widget build(BuildContext context) {
    final h = List.generate(24, (i) => i < hours.length ? hours[i] : 0);
    final peak = h.indexOf(h.fold(0, max));
    final total = h.fold(0, (a, b) => a + b);
    final (persona, line) = _persona(h);
    return Column(
      children: [
        SizedBox(
          height: 230,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size.square(230),
                painter: _ClockPainter(h, peak),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$peak:00',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    total == 0
                        ? ''
                        : '${(100 * h[peak] / total).round()}% of plays',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          persona,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(line, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ],
    );
  }
}

class _ClockPainter extends CustomPainter {
  _ClockPainter(this.hours, this.peak);
  final List<int> hours;
  final int peak;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final outer = size.shortestSide / 2 - 16;
    final inner = outer * 0.38;
    final top = hours.fold(0, max);
    const step = 2 * pi / 24;
    const gap = 0.035;

    canvas.drawCircle(
      c,
      outer,
      Paint()
        ..color = Colors.white10
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(
      c,
      inner,
      Paint()
        ..color = Colors.white10
        ..style = PaintingStyle.stroke,
    );
    for (var h = 0; h < 24; h++) {
      final v = hours[h];
      final r = top == 0 ? inner : inner + (outer - inner) * v / top;
      if (r <= inner + 0.5) continue;
      final a0 = -pi / 2 + h * step + gap;
      final a1 = a0 + step - 2 * gap;
      final path = Path()
        ..arcTo(Rect.fromCircle(center: c, radius: r), a0, a1 - a0, true)
        ..arcTo(Rect.fromCircle(center: c, radius: inner), a1, a0 - a1, false)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = h == peak
              ? AppColors.primary
              : AppColors.primary.withValues(alpha: 0.3 + 0.5 * v / top),
      );
    }
    for (final h in [0, 6, 12, 18]) {
      final a = -pi / 2 + h * step + step / 2;
      final tp = TextPainter(
        text: TextSpan(
          text: '$h',
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final p = c + Offset(cos(a), sin(a)) * (outer + 9);
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ClockPainter old) =>
      old.peak != peak || old.hours.join(",") != hours.join(",");
}

/// Plays per day of the week, as an average day of each kind.
class _Weekdays extends StatelessWidget {
  const _Weekdays({required this.d});
  final StatsDetails d;

  @override
  Widget build(BuildContext context) {
    final plays = [for (final w in d.weekdays) w.plays];
    if (plays.length < 7) return const SizedBox.shrink();
    final best = plays.indexOf(plays.fold(0, max));
    final weekend = plays[5] + plays[6];
    final weekdays = plays.take(5).fold<int>(0, (a, b) => a + b);
    // Per day, so a weekend day weighs as much as a weekday.
    final weekendLean = weekend / 2 > weekdays / 5 * 1.15
        ? 'You listen more at the weekend'
        : weekdays / 5 > weekend / 2 * 1.15
        ? 'You listen more on weekdays'
        : 'Weekdays and weekends look alike';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Bars(
          values: plays,
          height: 90,
          label: (i) => const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][i],
        ),
        const SizedBox(height: 10),
        Text(
          'Most plays on ${_weekdayNames[best]}s',
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
        Text(
          weekendLean,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}

/// Horizontal bars: a name, a bar and a share.
class _Shares extends StatelessWidget {
  const _Shares({required this.rows, this.total, this.note});

  final List<(String, int)> rows;

  /// What the shares are of (default: the rows' sum).
  final int? total;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final sum = total ?? rows.fold<int>(0, (n, r) => n + r.$2);
    final top = rows.fold<int>(0, (n, r) => max(n, r.$2));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, n) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: top == 0 ? 0 : n / top,
                      minHeight: 8,
                      backgroundColor: Colors.white10,
                      color: n == top
                          ? AppColors.primary
                          : AppColors.primary.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    sum == 0
                        ? ''
                        : '${(100 * n / sum).round()}% · ${_compact(n)}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(
            note!,
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ],
      ],
    );
  }
}
