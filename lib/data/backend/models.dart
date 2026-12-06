import 'package:echo_mpd/data/backend/playlist_rules.dart';
import 'package:equatable/equatable.dart';

export 'package:echo_mpd/data/backend/playlist_rules.dart';
export 'package:echo_mpd/data/backend/scrobble_stats.dart';

/// Which kind of server the app talks to.
enum BackendKind {
  mpd,
  echo;

  String get label => switch (this) {
    BackendKind.mpd => 'MPD',
    BackendKind.echo => 'Echo Music Daemon',
  };

  int get defaultPort => switch (this) {
    BackendKind.mpd => 6600,
    BackendKind.echo => 6681,
  };

  static BackendKind fromName(String? name) => BackendKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => BackendKind.mpd,
  );
}

enum PlayState { play, pause, stop }

/// What changed on the server (comparable to MPD's idle subsystems).
enum BackendChange {
  player,
  queue,
  database,
  playlists,
  favorites,
  options,
  mixer,
  update,
  outputs,
}

enum BackendConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,

  /// The server can't be reached but cached data (library, downloads) is usable.
  offline,
}

/// Error raised by backend commands, with a user presentable message.
class BackendException implements Exception {
  const BackendException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A song, independent of the server it comes from.
///
/// [file] identifies the song (MPD URI, or the path inside the Echo library).
/// [id] and [pos] are only set for queue entries.
class Track extends Equatable {
  const Track({
    required this.file,
    this.echoId,
    this.id,
    this.pos,
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.date,
    this.trackNumber = 0,
    this.discNumber = 0,
    this.length = Duration.zero,
    this.lastModified,
    this.addedAt,
    this.coverId,
    this.ytmUrl,
    this.spotifyUrl,
    this.youtubeUrl,
    this.codec,
    this.bitrate,
    this.sampleRate,
    this.favorite = false,
    this.playCount,
    this.hasEmbeddedLyrics = false,
  });

  final String file;

  /// Track id on an Echo server.
  final int? echoId;

  /// Queue entry id (MPD song id, Echo queue id).
  final int? id;

  /// Position in the queue.
  final int? pos;

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final String? date;
  final int trackNumber;
  final int discNumber;
  final Duration length;
  final DateTime? lastModified;

  /// When the file was first added to the library (Echo).
  final DateTime? addedAt;
  final String? coverId;
  final String? ytmUrl;
  final String? spotifyUrl;
  final String? youtubeUrl;
  final String? codec;
  final int? bitrate;
  final int? sampleRate;
  final bool favorite;
  final int? playCount;
  final bool hasEmbeddedLyrics;

  String get displayTitle {
    final t = title;
    if (t != null && t.isNotEmpty) return t;
    final name = file.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  String get displayArtist {
    final a = artist;
    if (a != null && a.isNotEmpty) return a;
    return displayAlbumArtist;
  }

  /// The artist an album is grouped under: AlbumArtist, else Artist.
  String get displayAlbumArtist {
    final aa = albumArtist;
    if (aa != null && aa.isNotEmpty) return aa;
    final a = artist;
    if (a != null && a.isNotEmpty) return a;
    return 'Unknown Artist';
  }

  String get displayAlbum {
    final a = album;
    if (a != null && a.isNotEmpty) return a;
    return 'Unknown Album';
  }

  bool get hasAlbum => album?.isNotEmpty ?? false;

  /// Four digit year parsed from the date, if any.
  String? get year {
    final d = date;
    if (d == null || d.length < 4) return null;
    return d.substring(0, 4);
  }

  /// "Recently added" ordering key.
  DateTime? get added => addedAt ?? lastModified;

  Track copyWith({int? id, int? pos, bool? favorite}) => Track(
    file: file,
    echoId: echoId,
    id: id ?? this.id,
    pos: pos ?? this.pos,
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    genre: genre,
    date: date,
    trackNumber: trackNumber,
    discNumber: discNumber,
    length: length,
    lastModified: lastModified,
    addedAt: addedAt,
    coverId: coverId,
    ytmUrl: ytmUrl,
    spotifyUrl: spotifyUrl,
    youtubeUrl: youtubeUrl,
    codec: codec,
    bitrate: bitrate,
    sampleRate: sampleRate,
    favorite: favorite ?? this.favorite,
    playCount: playCount,
    hasEmbeddedLyrics: hasEmbeddedLyrics,
  );

  /// Queue-independent copy (used when re-adding songs elsewhere).
  Track get withoutQueueInfo => id == null && pos == null
      ? this
      : Track.fromJson(
          toJson()
            ..remove('qid')
            ..remove('pos'),
        );

  Map<String, dynamic> toJson() => {
    'file': file,
    if (echoId != null) 'echo_id': echoId,
    if (id != null) 'qid': id,
    if (pos != null) 'pos': pos,
    if (title != null) 'title': title,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    if (albumArtist != null) 'album_artist': albumArtist,
    if (genre != null) 'genre': genre,
    if (date != null) 'date': date,
    'track_no': trackNumber,
    'disc_no': discNumber,
    'duration_ms': length.inMilliseconds,
    if (lastModified != null) 'modified': lastModified!.millisecondsSinceEpoch,
    if (addedAt != null) 'added_at_ms': addedAt!.millisecondsSinceEpoch,
    if (coverId != null) 'cover_id': coverId,
    if (ytmUrl != null) 'ytm_url': ytmUrl,
    if (spotifyUrl != null) 'spotify_url': spotifyUrl,
    if (youtubeUrl != null) 'youtube_url': youtubeUrl,
    if (codec != null) 'codec': codec,
    if (bitrate != null) 'bitrate': bitrate,
    if (sampleRate != null) 'sample_rate': sampleRate,
    'favorite': favorite,
    if (playCount != null) 'play_count': playCount,
    'embedded_lyrics': hasEmbeddedLyrics,
  };

  /// Reads [toJson] output.
  factory Track.fromJson(Map<String, dynamic> j) => Track(
    file: j['file'] as String,
    echoId: j['echo_id'] as int?,
    id: j['qid'] as int?,
    pos: j['pos'] as int?,
    title: j['title'] as String?,
    artist: j['artist'] as String?,
    album: j['album'] as String?,
    albumArtist: j['album_artist'] as String?,
    genre: j['genre'] as String?,
    date: j['date'] as String?,
    trackNumber: (j['track_no'] as int?) ?? 0,
    discNumber: (j['disc_no'] as int?) ?? 0,
    length: Duration(milliseconds: (j['duration_ms'] as int?) ?? 0),
    lastModified: _ms(j['modified']),
    addedAt: _ms(j['added_at_ms']),
    coverId: j['cover_id'] as String?,
    ytmUrl: j['ytm_url'] as String?,
    spotifyUrl: j['spotify_url'] as String?,
    youtubeUrl: j['youtube_url'] as String?,
    codec: j['codec'] as String?,
    bitrate: j['bitrate'] as int?,
    sampleRate: j['sample_rate'] as int?,
    favorite: (j['favorite'] as bool?) ?? false,
    playCount: j['play_count'] as int?,
    hasEmbeddedLyrics: (j['embedded_lyrics'] as bool?) ?? false,
  );

  /// Reads a track object of the Echo daemon API.
  factory Track.fromEcho(Map<String, dynamic> j) {
    String? str(String k) {
      final v = j[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    final year = j['year'];
    return Track(
      file: j['path'] as String,
      echoId: j['id'] as int,
      id: j['qid'] as int?,
      title: str('title'),
      artist: str('artist'),
      album: str('album'),
      albumArtist: str('album_artist'),
      genre: str('genre'),
      date: str('date') ?? (year is int ? '$year' : null),
      trackNumber: (j['track_no'] as int?) ?? 0,
      discNumber: (j['disc_no'] as int?) ?? 0,
      length: Duration(milliseconds: (j['duration_ms'] as int?) ?? 0),
      addedAt: _sec(j['added_at']),
      lastModified: _sec(j['updated_at']),
      coverId: str('cover_id'),
      ytmUrl: str('ytm_url'),
      spotifyUrl: str('spotify_url'),
      youtubeUrl: str('youtube_url'),
      codec: str('codec'),
      bitrate: j['bitrate'] as int?,
      sampleRate: j['sample_rate'] as int?,
      favorite: (j['favorite'] as bool?) ?? false,
      playCount: j['play_count'] as int?,
      hasEmbeddedLyrics: ((j['lyrics'] as int?) ?? 0) > 0,
    );
  }

  @override
  List<Object?> get props => [
    file,
    echoId,
    id,
    pos,
    title,
    artist,
    album,
    albumArtist,
    length,
    coverId,
    favorite,
  ];
}

DateTime? _ms(Object? v) =>
    v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
DateTime? _sec(Object? v) =>
    v is int ? DateTime.fromMillisecondsSinceEpoch(v * 1000) : null;

/// Playback state and options.
class PlaybackStatus extends Equatable {
  const PlaybackStatus({
    this.state = PlayState.stop,
    this.songIndex,
    this.songId,
    this.elapsed,
    this.duration,
    this.random = false,
    this.repeat = false,
    this.single = false,
    this.consume = false,
    this.volume,
    this.crossfade = 0,
    this.updating = false,
  });

  final PlayState state;
  final int? songIndex;
  final int? songId;
  final Duration? elapsed;
  final Duration? duration;
  final bool random;
  final bool repeat;
  final bool single;
  final bool consume;

  /// `null` when volume can't be controlled.
  final int? volume;
  final int crossfade;

  /// A library update is running.
  final bool updating;

  @override
  List<Object?> get props => [
    state,
    songIndex,
    songId,
    elapsed,
    duration,
    random,
    repeat,
    single,
    consume,
    volume,
    crossfade,
    updating,
  ];
}

class PlaylistInfo extends Equatable {
  const PlaylistInfo({
    required this.name,
    this.echoId,
    this.lastModified,
    this.trackCount,
    this.rules,
  });

  final String name;
  final int? echoId;
  final DateTime? lastModified;
  final int? trackCount;

  /// Set for rule-based playlists (Echo): the server picks their tracks, so
  /// they can't be edited by hand.
  final PlaylistRules? rules;

  bool get isRuleBased => rules != null;

  @override
  List<Object?> get props => [name, echoId, lastModified, trackCount, rules];
}

class ServerStats extends Equatable {
  const ServerStats({
    this.artists,
    this.albums,
    this.songs,
    this.playtime,
    this.uptime,
    this.lastUpdate,
  });

  final int? artists;
  final int? albums;
  final int? songs;

  /// Sum of all song durations.
  final Duration? playtime;
  final Duration? uptime;

  /// When the library was last scanned.
  final DateTime? lastUpdate;

  @override
  List<Object?> get props => [
    artists,
    albums,
    songs,
    playtime,
    uptime,
    lastUpdate,
  ];
}

class OutputInfo extends Equatable {
  const OutputInfo({
    required this.id,
    required this.name,
    required this.enabled,
    this.plugin,
  });

  final int id;
  final String name;
  final bool enabled;
  final String? plugin;

  @override
  List<Object?> get props => [id, name, enabled, plugin];
}

/// Lyrics as served by the backend.
/// What a rule-based playlist would hold (see [PlaylistRules]).
class RulePreview {
  const RulePreview({
    required this.trackCount,
    required this.duration,
    required this.tracks,
  });

  final int trackCount;
  final Duration duration;

  /// The first few of them.
  final List<Track> tracks;
}

class ServerLyrics {
  const ServerLyrics({
    required this.source,
    required this.synced,
    required this.lines,
    this.plain,
  });

  final String source;
  final bool synced;

  /// (start ms, text) pairs; empty for unsynced lyrics.
  final List<(int, String)> lines;
  final String? plain;

  bool get isEmpty => lines.isEmpty && (plain == null || plain!.trim().isEmpty);
}

/// What a backend can do; the UI hides what isn't supported.
class BackendCapabilities {
  const BackendCapabilities({
    this.crossfade = false,
    this.outputs = false,
    this.serverLyrics = false,
    this.streaming = false,
    this.fullRescan = false,
    this.scrobbleSync = false,
    this.rulePlaylists = false,
  });

  final bool crossfade;
  final bool outputs;
  final bool serverLyrics;

  /// Audio files can be fetched over HTTP (local playback, downloads).
  final bool streaming;
  final bool fullRescan;

  /// Plays made on the phone can be reported to the server.
  final bool scrobbleSync;

  /// Playlists filled by rules (see [PlaylistRules]).
  final bool rulePlaylists;
}
