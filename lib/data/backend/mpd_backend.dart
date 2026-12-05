import 'dart:async';
import 'dart:typed_data';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/service/settings.dart';

/// [MusicBackend] on top of an MPD server.
class MpdBackend implements MusicBackend {
  MpdBackend({MpdRepository? repository, this.httpBaseUrl})
    : mpd = repository ?? MpdRepository();

  final MpdRepository mpd;

  /// Optional URL under which the music directory is served over HTTP
  /// (e.g. by nginx), enabling playback on the phone and downloads.
  String? httpBaseUrl;

  static const favoritesPlaylist = Settings.defaultFavoritePlaylistName;

  Future<void> connect({required String host, required int port}) =>
      mpd.connect(host: host, port: port);

  // ---------------------------------------------------------------------------
  // Mapping
  // ---------------------------------------------------------------------------

  static Track toTrack(MpdSong s) => Track(
    file: s.file,
    id: s.id,
    pos: s.pos,
    title: s.title?.join(' / '),
    artist: s.artist?.join(' / '),
    album: s.album?.firstOrNull,
    albumArtist: s.albumArtist?.firstOrNull,
    genre: s.genre?.firstOrNull,
    date: s.date?.firstOrNull ?? s.originalDate?.firstOrNull,
    trackNumber: s.trackNumber,
    discNumber: s.discNumber,
    length: s.length,
    lastModified: s.lastModified,
  );

  static Track? _maybe(MpdSong? s) => s == null ? null : toTrack(s);

  static PlaybackStatus toStatus(MpdStatus s) => PlaybackStatus(
    state: switch (s.state) {
      MpdState.play => PlayState.play,
      MpdState.pause => PlayState.pause,
      _ => PlayState.stop,
    },
    songIndex: s.song,
    songId: s.songid,
    elapsed: s.elapsed == null
        ? null
        : Duration(microseconds: (s.elapsed! * 1000000).round()),
    duration: s.duration == null
        ? null
        : Duration(microseconds: (s.duration! * 1000000).round()),
    random: s.random ?? false,
    repeat: s.repeat ?? false,
    single: s.single == MpdSingle.enabled,
    consume: s.consume ?? false,
    volume: (s.volume == null || s.volume! < 0) ? null : s.volume,
    crossfade: s.crossfade ?? 0,
    updating: s.updatingDb != null,
  );

  static BackendChange? _change(MpdSubsystem s) => switch (s) {
    MpdSubsystem.database => BackendChange.database,
    MpdSubsystem.update => BackendChange.update,
    MpdSubsystem.storedPlaylist => BackendChange.playlists,
    MpdSubsystem.playlist => BackendChange.queue,
    MpdSubsystem.player => BackendChange.player,
    MpdSubsystem.mixer => BackendChange.mixer,
    MpdSubsystem.output => BackendChange.outputs,
    MpdSubsystem.options => BackendChange.options,
    _ => null,
  };

  static BackendConnectionStatus _conn(MpdConnectionStatus s) => switch (s) {
    MpdConnectionStatus.disconnected => BackendConnectionStatus.disconnected,
    MpdConnectionStatus.connecting => BackendConnectionStatus.connecting,
    MpdConnectionStatus.connected => BackendConnectionStatus.connected,
    MpdConnectionStatus.reconnecting => BackendConnectionStatus.reconnecting,
  };

  Future<T> _w<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on MpdCommandException catch (e) {
      throw BackendException(e.message);
    }
  }

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  @override
  BackendKind get kind => BackendKind.mpd;

  @override
  BackendCapabilities get capabilities => BackendCapabilities(
    crossfade: true,
    outputs: true,
    streaming: httpBaseUrl != null && httpBaseUrl!.isNotEmpty,
  );

  @override
  Stream<BackendConnectionStatus> get connectionStatusStream =>
      mpd.connectionStatusStream.map(_conn);
  @override
  BackendConnectionStatus get connectionStatus => _conn(mpd.connectionStatus);
  @override
  bool get isConnected => mpd.isConnected;

  @override
  Stream<Set<BackendChange>> get changes =>
      mpd.changes.map((s) => s.map(_change).whereType<BackendChange>().toSet());

  @override
  Stream<Track?> get currentSongStream => mpd.currentSongStream.map(_maybe);
  @override
  Stream<PlaybackStatus> get statusStream => mpd.statusStream.map(toStatus);
  @override
  Stream<List<Track>> get queueStream =>
      mpd.queueStream.map((q) => q.map(toTrack).toList(growable: false));

  @override
  Track? get currentSong => _maybe(mpd.currentSong);
  @override
  PlaybackStatus get status => toStatus(mpd.status);
  @override
  List<Track> get queue => mpd.queue.map(toTrack).toList(growable: false);

  @override
  String? get host => mpd.host;
  @override
  int? get port => mpd.port;
  @override
  String? get serverVersion =>
      mpd.protocolVersion == null ? null : 'MPD ${mpd.protocolVersion}';

  @override
  void pause() => mpd.pause();
  @override
  void resume() => mpd.resume();
  @override
  Future<void> reconnectNow() => mpd.reconnectNow();
  @override
  Future<void> disconnect() => mpd.disconnect();
  @override
  Future<void> dispose() => mpd.dispose();

  // ---------------------------------------------------------------------------
  // Playback & queue
  // ---------------------------------------------------------------------------

  @override
  Future<void> togglePlayPause() => _w(mpd.togglePlayPause);
  @override
  Future<void> playAt(int position) => _w(() => mpd.playAt(position));
  @override
  Future<void> playId(int id) => _w(() => mpd.playId(id));
  @override
  Future<void> next() => _w(mpd.next);
  @override
  Future<void> previous() => _w(mpd.previous);
  @override
  Future<void> stop() => _w(mpd.stop);
  @override
  Future<void> seek(Duration position) => _w(() => mpd.seek(position));
  @override
  Future<void> setRandom(bool value) => _w(() => mpd.setRandom(value));
  @override
  Future<void> setRepeat(bool value) => _w(() => mpd.setRepeat(value));
  @override
  Future<void> setSingle(bool value) =>
      _w(() => mpd.setSingle(value ? MpdSingle.enabled : MpdSingle.disabled));
  @override
  Future<void> setConsume(bool value) => _w(() => mpd.setConsume(value));
  @override
  Future<void> setVolume(int volume) => _w(() => mpd.setVolume(volume));
  @override
  Future<void> setCrossfade(int seconds) => _w(() => mpd.setCrossfade(seconds));

  @override
  Future<void> clearQueue() => _w(mpd.clearQueue);
  @override
  Future<void> shuffleQueue() => _w(mpd.shuffleQueue);
  @override
  Future<void> removeFromQueue(int id) => _w(() => mpd.removeFromQueue(id));
  @override
  Future<void> moveInQueue(int id, int to) => _w(() => mpd.moveInQueue(id, to));
  @override
  Future<void> addAllToQueue(List<Track> tracks) =>
      _w(() => mpd.addAllToQueue(tracks.map((t) => t.file)));

  @override
  Future<void> playNext(List<Track> tracks) => _w(() async {
    // Insert in reverse so the order is preserved after the current song.
    for (final t in tracks.reversed) {
      await mpd.playNext(t.file);
    }
  });

  @override
  Future<void> playNow(Track track) =>
      _w(() => mpd.playNow(MpdSong(file: track.file)));

  @override
  Future<void> replaceQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) => _w(
    () => mpd.replaceQueue(
      tracks.map((t) => t.file).toList(),
      startIndex: startIndex,
      shuffle: shuffle,
    ),
  );

  @override
  Future<void> replaceQueueWithLibrary({bool shuffle = true}) =>
      _w(() => mpd.replaceQueueWithLibrary(shuffle: shuffle));

  // ---------------------------------------------------------------------------
  // Playlists & favourites
  // ---------------------------------------------------------------------------

  @override
  Future<List<PlaylistInfo>> listPlaylists() => _w(() async {
    final all = await mpd.listPlaylists();
    return [
      for (final p in all)
        if (p.playlist != favoritesPlaylist)
          PlaylistInfo(name: p.playlist, lastModified: p.lastModified),
    ];
  });

  @override
  Future<List<Track>> playlistSongs(String name) =>
      _w(() async => (await mpd.playlistSongs(name)).map(toTrack).toList());

  @override
  Future<void> addToPlaylist(String name, List<Track> tracks) => _w(() async {
    for (final t in tracks) {
      await mpd.addToPlaylist(name, t.file);
    }
  });

  @override
  Future<void> removeFromPlaylist(String name, int position) =>
      _w(() => mpd.removeFromPlaylist(name, position));
  @override
  Future<void> moveInPlaylist(String name, int from, int to) =>
      _w(() => mpd.moveInPlaylist(name, from, to));
  @override
  Future<void> renamePlaylist(String name, String newName) =>
      _w(() => mpd.renamePlaylist(name, newName));
  @override
  Future<void> deletePlaylist(String name) =>
      _w(() => mpd.deletePlaylist(name));

  @override
  Future<void> saveQueueAsPlaylist(String name, List<Track> queue) =>
      _w(() => mpd.saveQueueAsPlaylist(name));

  @override
  Future<void> loadPlaylist(String name) => _w(() => mpd.loadPlaylist(name));

  @override
  Future<List<Track>> favorites() => playlistSongs(favoritesPlaylist);

  @override
  Future<void> setFavorite(Track track, bool favorite) => _w(() async {
    if (favorite) {
      await mpd.addToPlaylist(favoritesPlaylist, track.file);
      return;
    }
    final songs = await mpd.playlistSongs(favoritesPlaylist);
    // Remove from the end so earlier positions stay valid.
    for (var i = songs.length - 1; i >= 0; i--) {
      if (songs[i].file == track.file) {
        await mpd.removeFromPlaylist(favoritesPlaylist, i);
      }
    }
  });

  // ---------------------------------------------------------------------------
  // Library
  // ---------------------------------------------------------------------------

  @override
  Future<List<Track>> allSongs() =>
      _w(() async => (await mpd.allSongs()).map(toTrack).toList());

  @override
  Future<List<Track>> search(String query, {int limit = 200}) => _w(
    () async => (await mpd.search(query, limit: limit)).map(toTrack).toList(),
  );

  @override
  Future<ServerStats?> stats() async {
    final s = await mpd.stats();
    if (s == null) return null;
    return ServerStats(
      artists: s.artists,
      albums: s.albums,
      songs: s.songs,
      playtime: s.dbPlaytime,
      uptime: s.uptime,
      lastUpdate: s.dbUpdate,
    );
  }

  @override
  Future<List<OutputInfo>> outputs() => _w(() async {
    final outs = await mpd.outputs();
    return [
      for (final o in outs)
        if (o.outputId != null)
          OutputInfo(
            id: o.outputId!,
            name: o.outputname ?? 'Output ${o.outputId}',
            enabled: o.outputenabled ?? false,
            plugin: o.plugin,
          ),
    ];
  });

  @override
  Future<void> setOutputEnabled(int id, bool enabled) =>
      _w(() => mpd.setOutputEnabled(id, enabled));

  @override
  Future<void> updateDatabase({bool full = false}) => _w(mpd.updateDatabase);

  @override
  Future<Uint8List?> fetchCoverArt(Track track) =>
      mpd.fetchCoverArt(track.file);

  @override
  Future<ServerLyrics?> lyrics(Track track) async => null;

  @override
  Uri? streamUri(Track track) {
    final base = httpBaseUrl;
    if (base == null || base.isEmpty) return null;
    final encoded = track.file.split('/').map(Uri.encodeComponent).join('/');
    return Uri.parse('${base.endsWith('/') ? base : '$base/'}$encoded');
  }

  @override
  Map<String, String> get httpHeaders => const {};

  @override
  Future<bool> submitScrobbles(List<Map<String, dynamic>> scrobbles) async =>
      false;
}
