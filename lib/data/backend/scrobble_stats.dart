import 'package:equatable/equatable.dart';

/// Listening statistics from the Echo server's own play history
/// (`GET /stats/scrobbles`), not Last.fm's.
class ScrobbleStats extends Equatable {
  const ScrobbleStats({
    required this.plays,
    required this.listened,
    required this.tracks,
    required this.artists,
    required this.albums,
    this.firstPlayedAt,
    this.topTracks = const [],
    this.topArtists = const [],
    this.topAlbums = const [],
    this.days = const [],
    this.hours = const [],
    this.hoursListened,
    this.recent = const [],
  });

  final int plays;

  /// Unknown for Last.fm.
  final Duration? listened;
  final int tracks;
  final int artists;
  final int albums;
  final DateTime? firstPlayedAt;
  final List<StatsEntry> topTracks;
  final List<StatsEntry> topArtists;
  final List<StatsEntry> topAlbums;

  /// Days with plays, oldest first.
  final List<StatsDay> days;

  /// Plays per hour of the day (0–23).
  final List<int> hours;

  /// Listening time per hour of the day (0–23). Unknown for Last.fm and
  /// servers from before it was reported.
  final List<Duration>? hoursListened;

  /// The latest plays, newest first (whatever the range).
  final List<RecentPlay> recent;

  factory ScrobbleStats.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    List<StatsEntry> entries(
      String key,
      String Function(Map) name,
      String? Function(Map) sub,
    ) => [
      for (final e
          in (j[key] as List? ?? const []).cast<Map<String, dynamic>>())
        StatsEntry(
          name: name(e),
          subtitle: sub(e),
          trackId: (e['track_id'] as num?)?.toInt(),
          plays: n(e['plays']),
          listened: Duration(milliseconds: n(e['listened_ms'])),
        ),
    ];
    final first = j['first_played_at'];
    return ScrobbleStats(
      plays: n(j['plays']),
      listened: j['listened_ms'] == null
          ? null
          : Duration(milliseconds: n(j['listened_ms'])),
      tracks: n(j['tracks']),
      artists: n(j['artists']),
      albums: n(j['albums']),
      firstPlayedAt: first is num
          ? DateTime.fromMillisecondsSinceEpoch(first.toInt() * 1000)
          : null,
      topTracks: entries(
        'top_tracks',
        (e) => e['title'] as String,
        (e) => e['artist'] as String?,
      ),
      topArtists: entries(
        'top_artists',
        (e) => e['artist'] as String,
        (_) => null,
      ),
      topAlbums: entries(
        'top_albums',
        (e) => e['album'] as String,
        (e) => e['album_artist'] as String?,
      ),
      days: [
        for (final d
            in (j['days'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (DateTime.tryParse(d['day'] as String) case final day?)
            StatsDay(
              day,
              n(d['plays']),
              Duration(milliseconds: n(d['listened_ms'])),
            ),
      ],
      hours: [for (final h in (j['hours'] as List? ?? const [])) n(h)],
      hoursListened: switch (j['hours_listened_ms']) {
        final List l => [for (final ms in l) Duration(milliseconds: n(ms))],
        _ => null,
      },
      recent: [
        for (final r
            in (j['recent'] as List? ?? const []).cast<Map<String, dynamic>>())
          RecentPlay(
            title: r['title'] as String? ?? '',
            artist: r['artist'] as String? ?? '',
            album: r['album'] as String?,
            trackId: (r['track_id'] as num?)?.toInt(),
            playedAt: r['played_at'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (r['played_at'] as num).toInt() * 1000,
                  )
                : null,
          ),
      ],
    );
  }

  @override
  List<Object?> get props => [
    plays,
    listened,
    tracks,
    artists,
    albums,
    firstPlayedAt,
    topTracks,
    topArtists,
    topAlbums,
    days,
    hours,
    hoursListened,
    recent,
  ];
}

class StatsEntry extends Equatable {
  const StatsEntry({
    required this.name,
    this.subtitle,
    this.trackId,
    required this.plays,
    required this.listened,
  });

  final String name;
  final String? subtitle;

  /// A library track for the picture.
  final int? trackId;
  final int plays;
  final Duration listened;

  @override
  List<Object?> get props => [name, subtitle, trackId, plays, listened];
}

class StatsDay extends Equatable {
  const StatsDay(this.day, this.plays, this.listened);

  /// Local midnight.
  final DateTime day;
  final int plays;
  final Duration listened;

  @override
  List<Object?> get props => [day, plays, listened];
}

class RecentPlay extends Equatable {
  const RecentPlay({
    required this.title,
    required this.artist,
    this.album,
    this.trackId,
    this.playedAt,
  });

  final String title;
  final String artist;
  final String? album;

  /// The library track, for the picture and to play it.
  final int? trackId;

  /// `null` while it is playing (Last.fm's "now playing").
  final DateTime? playedAt;

  @override
  List<Object?> get props => [title, artist, album, trackId, playedAt];
}

/// "More stats": listening habits over a period.
class StatsDetails {
  const StatsDetails({
    required this.plays,
    required this.listened,
    required this.timedPlays,
    required this.uniqueTracks,
    required this.uniqueArtists,
    required this.daysInRange,
    required this.activeDays,
    required this.currentStreak,
    this.longestStreak,
    this.busiestDay,
    required this.sessions,
    this.longestSession,
    this.repeat,
    required this.days,
    required this.hours,
    required this.weekdays,
    required this.decades,
    required this.genres,
    required this.sources,
    this.newTracks,
    this.newArtists,
    this.avgTrack,
    this.longestTrack,
    this.libraryPlayed,
    this.libraryTotal,
    required this.partial,
  });

  final int plays;

  /// Of the plays whose length is known ([timedPlays] of them).
  final Duration listened;
  final int timedPlays;
  final int uniqueTracks;
  final int uniqueArtists;
  final int daysInRange;
  final int activeDays;
  final int currentStreak;
  final ({int days, DateTime start, DateTime end})? longestStreak;
  final StatsDay? busiestDay;
  final int sessions;
  final ({DateTime start, DateTime end, int plays})? longestSession;
  final ({String title, String artist, int? trackId, DateTime day, int plays})?
  repeat;
  final List<StatsDay> days;

  /// Per hour of the day, 0–23.
  final List<StatsSlot> hours;

  /// Monday first.
  final List<StatsSlot> weekdays;
  final List<({int decade, int plays, Duration listened})> decades;
  final List<({String name, int plays})> genres;
  final List<({String name, int plays})> sources;
  final int? newTracks;
  final int? newArtists;
  final Duration? avgTrack;
  final ({String title, String artist, int? trackId, Duration length})?
  longestTrack;
  final int? libraryPlayed;
  final int? libraryTotal;

  /// Not every play could be fetched (very long Last.fm periods).
  final bool partial;

  factory StatsDetails.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    Duration ms(Object? v) => Duration(milliseconds: n(v));
    DateTime day(Object? v) => DateTime.parse(v as String);
    DateTime at(Object? v) => DateTime.fromMillisecondsSinceEpoch(n(v) * 1000);
    List<Map<String, dynamic>> list(String k) =>
        (j[k] as List? ?? const []).cast<Map<String, dynamic>>();
    StatsDay statsDay(Map<String, dynamic> d) =>
        StatsDay(day(d['day']), n(d['plays']), ms(d['listened_ms']));
    List<StatsSlot> slots(String k) => [
      for (final s in list(k)) StatsSlot(n(s['plays']), ms(s['listened_ms'])),
    ];
    final streak = j['longest_streak'] as Map<String, dynamic>?;
    final session = j['longest_session'] as Map<String, dynamic>?;
    final repeat = j['repeat'] as Map<String, dynamic>?;
    final longest = j['longest_track'] as Map<String, dynamic>?;
    final library = j['library'] as Map<String, dynamic>?;
    final busiest = j['busiest_day'] as Map<String, dynamic>?;
    return StatsDetails(
      plays: n(j['plays']),
      listened: ms(j['listened_ms']),
      timedPlays: n(j['timed_plays']),
      uniqueTracks: n(j['unique_tracks']),
      uniqueArtists: n(j['unique_artists']),
      daysInRange: n(j['days_in_range']),
      activeDays: n(j['active_days']),
      currentStreak: n(j['current_streak']),
      longestStreak: streak == null
          ? null
          : (
              days: n(streak['days']),
              start: day(streak['start']),
              end: day(streak['end']),
            ),
      busiestDay: busiest == null ? null : statsDay(busiest),
      sessions: n(j['sessions']),
      longestSession: session == null
          ? null
          : (
              start: at(session['start']),
              end: at(session['end']),
              plays: n(session['plays']),
            ),
      repeat: repeat == null
          ? null
          : (
              title: repeat['title'] as String? ?? '',
              artist: repeat['artist'] as String? ?? '',
              trackId: (repeat['track_id'] as num?)?.toInt(),
              day: day(repeat['day']),
              plays: n(repeat['plays']),
            ),
      days: [for (final d in list('days')) statsDay(d)],
      hours: slots('hours'),
      weekdays: slots('weekdays'),
      decades: [
        for (final d in list('decades'))
          (
            decade: n(d['decade']),
            plays: n(d['plays']),
            listened: ms(d['listened_ms']),
          ),
      ],
      genres: [
        for (final g in list('genres'))
          (name: g['name'] as String? ?? '', plays: n(g['plays'])),
      ],
      sources: [
        for (final g in list('sources'))
          (name: g['name'] as String? ?? '', plays: n(g['plays'])),
      ],
      newTracks: (j['new_tracks'] as num?)?.toInt(),
      newArtists: (j['new_artists'] as num?)?.toInt(),
      avgTrack: j['avg_track_ms'] == null ? null : ms(j['avg_track_ms']),
      longestTrack: longest == null
          ? null
          : (
              title: longest['title'] as String? ?? '',
              artist: longest['artist'] as String? ?? '',
              trackId: (longest['track_id'] as num?)?.toInt(),
              length: ms(longest['ms']),
            ),
      libraryPlayed: library == null ? null : n(library['played']),
      libraryTotal: library == null ? null : n(library['total']),
      partial: j['partial'] == true,
    );
  }
}

class StatsSlot {
  const StatsSlot(this.plays, this.listened);
  final int plays;
  final Duration listened;
}
