import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:echo_mpd/data/backend/echo_backend.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/mpd_backend.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/local/local_player.dart';
import 'package:echo_mpd/data/local/local_store.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// The single [MusicBackend] the app talks to.
///
/// * Library, playlists and favourites come from the configured server
///   (MPD or Echo), or from the offline copy when an Echo server is unreachable.
/// * Playback and the queue go either to the server (remote mode) or to the
///   phone's own player (local mode), see [setLocalMode]. The two are
///   independent: each keeps its own queue and state, and switching only
///   changes which one the app shows and controls.
/// * Owns the per-server [LocalStore]: downloads and plays waiting to be reported.
class BackendRouter implements MusicBackend {
  BackendRouter({
    MpdBackend? mpd,
    EchoBackend? echo,
    LocalPlayer? local,
    this.offlineAfter = const Duration(seconds: 4),
  }) : mpd = mpd ?? MpdBackend(),
       echo = echo ?? EchoBackend(),
       local = local ?? LocalPlayer() {
    this.local.resolver = _sourceFor;
    this.local.onPlayed = _recordPlay;
    this.local.saveState = (json) async => _store?.setMeta('local_queue', json);
    _provider = this.mpd;
    _bindProvider();
    _bindPlayer();
    _nowPlayingSub = this.local.currentSongStream.listen(_reportNowPlaying);
  }

  late final StreamSubscription<Track?> _nowPlayingSub;

  void _reportNowPlaying(Track? track) {
    final p = _provider;
    // The phone may keep playing while the app controls the server.
    if (track == null || p is! EchoBackend) return;
    if (!_localMode && !local.isPlaying) return;
    p.nowPlaying(track).catchError((Object e) {
      debugPrint('now-playing not sent: $e');
    });
  }

  final MpdBackend mpd;
  final EchoBackend echo;
  final LocalPlayer local;

  late MusicBackend _provider;
  LocalStore? _store;
  ServerConfig? _config;
  bool _localMode = false;
  Timer? _flushTimer;

  /// A dropped connection counts as offline once it has been down this long.
  /// Shorter drops (the server restarting, a Wi-Fi hiccup) go unnoticed.
  final Duration offlineAfter;
  Timer? _offlineTimer;

  /// The server has been unreachable for [offlineAfter] or more.
  bool _unreachable = false;

  /// Local mode was switched on because the server went away, not by choice:
  /// switch back when it returns.
  bool _forcedLocal = false;

  /// Downloaded files of the current server: song file → local path.
  final Map<String, String> downloads = {};

  final _connCtrl = StreamController<BackendConnectionStatus>.broadcast();
  final _changesCtrl = StreamController<Set<BackendChange>>.broadcast();
  final _songCtrl = StreamController<Track?>.broadcast();
  final _statusCtrl = StreamController<PlaybackStatus>.broadcast();
  final _queueCtrl = StreamController<List<Track>>.broadcast();
  final _modeCtrl = StreamController<bool>.broadcast();
  final _storeCtrl = StreamController<void>.broadcast();

  final _providerSubs = <StreamSubscription<dynamic>>[];
  final _playerSubs = <StreamSubscription<dynamic>>[];

  MusicBackend get provider => _provider;
  LocalStore? get store => _store;
  ServerConfig? get config => _config;

  /// True when music plays on the phone.
  bool get localMode => _localMode;
  Stream<bool> get localModeStream => _modeCtrl.stream;

  /// Fires when a server's local store was opened or closed.
  Stream<void> get storeChanges => _storeCtrl.stream;

  PlayerBackend get _player => _localMode ? local : _provider;

  /// Whether the phone can play songs of this server (streaming or downloads).
  bool get canPlayLocally =>
      _provider.capabilities.streaming || downloads.isNotEmpty;

  // ---------------------------------------------------------------------------
  // Wiring
  // ---------------------------------------------------------------------------

  void _bindProvider() {
    for (final s in _providerSubs) {
      s.cancel();
    }
    _providerSubs
      ..clear()
      ..add(_provider.connectionStatusStream.listen(_onConnection))
      ..add(
        _provider.changes.listen((c) {
          // Player/queue changes of the server don't concern us in local mode.
          final relevant = _localMode
              ? c.difference({
                  BackendChange.player,
                  BackendChange.queue,
                  BackendChange.mixer,
                  BackendChange.options,
                })
              : c;
          if (relevant.isNotEmpty) _changesCtrl.add(relevant);
        }),
      );
  }

  void _bindPlayer() {
    for (final s in _playerSubs) {
      s.cancel();
    }
    final p = _player;
    _playerSubs
      ..clear()
      ..add(p.currentSongStream.listen(_songCtrl.add))
      ..add(p.statusStream.listen(_statusCtrl.add))
      ..add(p.queueStream.listen(_queueCtrl.add));
    // Replay the current values to listeners.
    _songCtrl.add(p.currentSong);
    _statusCtrl.add(p.status);
    _queueCtrl.add(p.queue);
    _changesCtrl.add({
      BackendChange.player,
      BackendChange.queue,
      BackendChange.options,
      BackendChange.mixer,
    });
  }

  void _onConnection(BackendConnectionStatus status) {
    if (status == BackendConnectionStatus.reconnecting) {
      // Stay quiet unless the server stays away.
      _offlineTimer ??= Timer(offlineAfter, () {
        _offlineTimer = null;
        _goOffline();
      });
      return;
    }
    _offlineTimer?.cancel();
    _offlineTimer = null;
    if (status == BackendConnectionStatus.offline) {
      _goOffline();
      return;
    }
    _unreachable = false;
    _connCtrl.add(status);
    if (status == BackendConnectionStatus.connected) {
      unawaited(flushScrobbles());
      unawaited(_returnToServer());
    }
  }

  void _goOffline() {
    if (_config == null) return;
    _unreachable = true;
    _connCtrl.add(BackendConnectionStatus.offline);
    unawaited(_fallBackToPhone());
  }

  /// With the server gone, the phone is the only player there is.
  Future<void> _fallBackToPhone() async {
    // Before `connect` finishes, it does this itself.
    if (_localMode || _store == null || !canPlayLocally) return;
    try {
      await setLocalMode(true);
      _forcedLocal = true;
    } on BackendException catch (e) {
      debugPrint('Switching to the phone failed: $e');
    }
  }

  /// Undoes [_fallBackToPhone], unless the phone is playing: that isn't
  /// interrupted.
  Future<void> _returnToServer() async {
    if (!_forcedLocal) return;
    _forcedLocal = false;
    if (!_localMode || local.status.state == PlayState.play) return;
    try {
      await setLocalMode(false);
    } on BackendException catch (e) {
      debugPrint('Switching back to the server failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Connecting
  // ---------------------------------------------------------------------------

  static String storeKey(ServerConfig c) =>
      '${c.kind.name}_${c.host}_${c.port}';

  Future<void> connect(ServerConfig config) async {
    await disconnect();
    _config = config;
    final store = await LocalStore.open(storeKey(config));
    // Read before anything can save over it.
    final saved = await store.getMeta('local_queue');
    try {
      switch (config.kind) {
        case BackendKind.mpd:
          mpd.httpBaseUrl = config.httpBaseUrl;
          _provider = mpd;
          _bindProvider();
          await mpd.connect(host: config.host, port: config.port);
        case BackendKind.echo:
          _provider = echo;
          _bindProvider();
          await echo.connect(
            host: config.host,
            port: config.port,
            token: config.token,
            store: store,
          );
      }
    } catch (_) {
      await store.close();
      _config = null;
      rethrow;
    }
    _store = store;
    await _loadDownloads();
    if (saved != null && local.queue.isEmpty) await local.restore(saved);
    // Offline: the phone is the only player there is.
    if (_provider.connectionStatus == BackendConnectionStatus.offline) {
      _unreachable = true;
      if (!_localMode) {
        await setLocalMode(true);
        _forcedLocal = true;
      }
    }
    _bindPlayer();
    _storeCtrl.add(null);
    _flushTimer = Timer.periodic(
      const Duration(minutes: 10),
      (_) => flushScrobbles(),
    );
    _connCtrl.add(connectionStatus);
  }

  Future<void> _loadDownloads() async {
    downloads.clear();
    for (final d in await _store!.downloads()) {
      if (File(d.path).existsSync()) {
        downloads[d.track.file] = d.path;
      } else {
        await _store!.removeDownload(d.track.file);
      }
    }
  }

  @override
  Future<void> disconnect() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    _offlineTimer?.cancel();
    _offlineTimer = null;
    _unreachable = false;
    _forcedLocal = false;
    final store = _store;
    // Detach first so clearing the phone's queue doesn't overwrite the one
    // saved for this server.
    _store = null;
    // The phone's queue belongs to this server; don't carry it to the next.
    await local.clearQueue();
    await _provider.disconnect();
    await store?.close();
    // Each server starts in remote mode; the saved preference is applied
    // after connecting (see MpdConnectionBloc).
    if (_localMode) {
      _localMode = false;
      _bindPlayer();
      _modeCtrl.add(false);
    }
    _config = null;
    downloads.clear();
    _storeCtrl.add(null);
  }

  // ---------------------------------------------------------------------------
  // Local / remote
  // ---------------------------------------------------------------------------

  /// Switches which player the app shows and controls: the phone's or the
  /// server's. Neither queue nor playback is touched, so each target keeps
  /// its own, and switching back finds it as it was.
  Future<void> setLocalMode(bool value) async {
    // A deliberate choice: don't undo it when the server comes back.
    _forcedLocal = false;
    if (value == _localMode) return;
    if (value && !canPlayLocally) {
      throw BackendException(
        _provider.kind == BackendKind.mpd
            ? 'To play on this phone, add the music HTTP URL when connecting to MPD (Settings → Change server)'
            : 'Nothing can be played on this phone yet',
      );
    }
    _localMode = value;
    _bindPlayer();
    _modeCtrl.add(value);
  }

  /// Whether playback can move between the phone and the server
  /// ([continueElsewhere]): an Echo server that is online.
  bool get canContinueElsewhere =>
      _provider is EchoBackend && _provider.isConnected && !_unreachable;

  /// "Continue on the server / on this phone": moves the queue, the position
  /// and whether it plays to the other player, then switches to it. The
  /// current track's play goes along, so it's scrobbled once, from when it began.
  Future<void> continueElsewhere() async {
    final p = _provider;
    if (p is! EchoBackend || !canContinueElsewhere) {
      throw const BackendException(
        'Moving playback needs an Echo server that is online',
      );
    }
    if (_localMode) {
      final h = await local.release();
      if (h != null) {
        try {
          await p.handoff(
            h.queue,
            index: h.index,
            position: h.position,
            play: h.playing,
            startedAt: h.startedAt,
            listened: h.listened,
            counted: h.counted,
            modes: (
              random: h.random,
              repeat: h.repeat,
              single: h.single,
              consume: h.consume,
            ),
          );
        } catch (_) {
          await local.undoRelease(h);
          rethrow;
        }
      }
      await setLocalMode(false);
    } else {
      if (!canPlayLocally) {
        throw const BackendException('Nothing can be played on this phone yet');
      }
      final modes = p.status;
      final r = await p.release();
      final queue = p.queue;
      final index = r['index'] as int?;
      if (queue.isNotEmpty && index != null && index < queue.length) {
        final carry = r['carry'] as Map<String, dynamic>?;
        try {
          await local.takeOver(
            queue,
            index: index,
            position: Duration(milliseconds: (r['position_ms'] as int?) ?? 0),
            play: r['was_playing'] == true,
            startedAt: carry == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    (carry['started_at'] as int) * 1000,
                  ),
            listened: Duration(
              milliseconds: (carry?['played_ms'] as int?) ?? 0,
            ),
            counted: carry?['counted'] == true,
          );
          // Repeat, single, consume and random, as the server had them.
          await local.setRepeat(modes.repeat);
          await local.setSingle(modes.single);
          await local.setConsume(modes.consume);
          await local.setRandom(modes.random);
        } catch (_) {
          // The phone can't play it: let the server go on.
          if (r['was_playing'] == true) unawaited(p.togglePlayPause());
          rethrow;
        }
      }
      await setLocalMode(true);
      _reportNowPlaying(local.currentSong);
    }
  }

  AudioSource? _sourceFor(Track track) {
    final path = downloads[track.file];
    final art = _artUri(track);
    if (path != null) {
      return AudioSource.file(
        path,
        tag: LocalPlayer.mediaItem(track, artUri: art),
      );
    }
    if (!_provider.isConnected &&
        _provider.connectionStatus != BackendConnectionStatus.reconnecting) {
      return null;
    }
    final uri = _provider.streamUri(track);
    if (uri == null) return null;
    return AudioSource.uri(
      uri,
      headers: _provider.httpHeaders,
      tag: LocalPlayer.mediaItem(track, artUri: art),
    );
  }

  /// The cover of [t] (Echo servers), for the media notification.
  Uri? artUri(Track t) => _artUri(t);

  Uri? _artUri(Track t) {
    if (_provider is! EchoBackend || t.coverId == null) return null;
    final stream = _provider.streamUri(t);
    if (stream == null) return null;
    return stream.replace(
      path: '/api/covers/${t.coverId}',
      queryParameters: {...stream.queryParameters, 'size': 'medium'},
    );
  }

  // ---------------------------------------------------------------------------
  // Scrobbles from the phone
  // ---------------------------------------------------------------------------

  void _recordPlay(Track track, DateTime startedAt) {
    final store = _store;
    if (store == null) return;
    final id =
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
    unawaited(
      store
          .addScrobble(id, {
            'id': id,
            if (track.echoId != null) 'track_id': track.echoId,
            'title': track.displayTitle,
            'artist': track.displayArtist,
            if (track.hasAlbum) 'album': track.displayAlbum,
            'album_artist': track.displayAlbumArtist,
            'duration_ms': track.length.inMilliseconds,
            'played_at': startedAt.millisecondsSinceEpoch ~/ 1000,
          })
          .then((_) => flushScrobbles()),
    );
  }

  bool _flushing = false;

  /// Reports stored plays to the server, if it accepts them and is reachable.
  Future<void> flushScrobbles() async {
    final store = _store;
    if (_flushing ||
        store == null ||
        !_provider.capabilities.scrobbleSync ||
        !_provider.isConnected) {
      return;
    }
    _flushing = true;
    try {
      while (true) {
        final pending = await store.pendingScrobbles(limit: 100);
        if (pending.isEmpty) break;
        final ok = await _provider.submitScrobbles(pending);
        if (!ok) break;
        await store.removeScrobbles(pending.map((s) => s['id'] as String));
      }
    } catch (e) {
      debugPrint('Scrobble upload deferred: $e');
    } finally {
      _flushing = false;
    }
  }

  Future<int> pendingScrobbleCount() async =>
      await _store?.pendingScrobbleCount() ?? 0;

  // ---------------------------------------------------------------------------
  // MusicBackend: connection & server
  // ---------------------------------------------------------------------------

  @override
  BackendKind get kind => _provider.kind;
  @override
  BackendCapabilities get capabilities => _provider.capabilities;
  @override
  Stream<BackendConnectionStatus> get connectionStatusStream =>
      _connCtrl.stream;
  @override
  BackendConnectionStatus get connectionStatus => _unreachable
      ? BackendConnectionStatus.offline
      : _provider.connectionStatus;
  @override
  bool get isConnected => _provider.isConnected;
  @override
  Stream<Set<BackendChange>> get changes => _changesCtrl.stream;
  @override
  String? get host => _provider.host;
  @override
  int? get port => _provider.port;
  @override
  String? get serverVersion => _provider.serverVersion;

  // Rule-based playlists (Echo) ------------------------------------------------

  EchoBackend get _echoOnline {
    final p = _provider;
    if (p is! EchoBackend) {
      throw const BackendException('Rule-based playlists need an Echo server');
    }
    if (!p.isConnected) {
      throw const BackendException(
        'The server is offline: rule-based playlists can be edited once it is back',
      );
    }
    return p;
  }

  Future<RulePreview> previewRules(PlaylistRules rules) =>
      _echoOnline.previewRules(rules);

  Future<PlaylistInfo> createRulePlaylist(String name, PlaylistRules rules) =>
      _echoOnline.createRulePlaylist(name, rules);

  Future<PlaylistInfo> updateRulePlaylist(
    String name, {
    required PlaylistRules rules,
    String? newName,
  }) => _echoOnline.updateRulePlaylist(name, rules: rules, newName: newName);

  /// Listening stats from the Echo server's play history. The last answer
  /// for each [key] is kept, so they still show offline (`cached: true`).
  /// [limit]: entries per top list (the server allows up to 200).
  Future<(ScrobbleStats, {bool cached})> scrobbleStats(
    String range, {
    DateTime? from,
    DateTime? to,
    bool lastfm = false,
    int limit = 10,
  }) async {
    final (json, :cached) = await _statsCall(
      'stats_${lastfm ? 'lastfm' : 'echo'}_${_rangeKey(range, from, to)}'
      '${limit == 10 ? '' : '_top$limit'}',
      lastfm,
      (p) => p.scrobbleStats(
        from: from,
        to: to,
        range: range,
        lastfm: lastfm,
        limit: limit,
      ),
    );
    return (ScrobbleStats.fromJson(json), cached: cached);
  }

  /// "More stats" for the same period as [scrobbleStats].
  Future<(StatsDetails, {bool cached})> statsDetails(
    String range, {
    DateTime? from,
    DateTime? to,
    bool lastfm = false,
  }) async {
    final (json, :cached) = await _statsCall(
      'details_${lastfm ? 'lastfm' : 'echo'}_${_rangeKey(range, from, to)}',
      lastfm,
      (p) => p.statsDetails(from: from, to: to, lastfm: lastfm),
    );
    return (StatsDetails.fromJson(json), cached: cached);
  }

  static String _rangeKey(String range, DateTime? from, DateTime? to) =>
      range == 'custom'
      ? 'custom_${from?.millisecondsSinceEpoch}_${to?.millisecondsSinceEpoch}'
      : range;

  /// Asks the server and saves the answer under [metaKey]; offline, answers
  /// with the saved copy.
  Future<(Map<String, dynamic>, {bool cached})> _statsCall(
    String metaKey,
    bool lastfm,
    Future<Map<String, dynamic>> Function(EchoBackend) call,
  ) async {
    final p = _provider;
    if (p is! EchoBackend) {
      throw const BackendException('Stats need an Echo server');
    }
    if (p.isConnected) {
      try {
        final json = await call(p);
        await _store?.setMeta(metaKey, jsonEncode(json));
        return (json, cached: false);
      } on BackendException catch (e) {
        // A refusal from Last.fm (not set up, bad key) is worth showing;
        // anything else falls back to the last answer below.
        if (lastfm && p.isConnected) {
          final saved = await _store?.getMeta(metaKey);
          if (saved == null) rethrow;
        }
        debugPrint('Stats: $e');
      }
    }
    final saved = await _store?.getMeta(metaKey);
    if (saved == null) {
      throw const BackendException('Stats need a connection to the server');
    }
    return (jsonDecode(saved) as Map<String, dynamic>, cached: true);
  }

  /// The server is unreachable (and has been for a few seconds): only
  /// downloaded music plays, and only on the phone.
  bool get isOffline => connectionStatus == BackendConnectionStatus.offline;

  /// Whether the app is on screen; the media notification follows it.
  final appVisible = ValueNotifier<bool>(true);

  /// The app went to the background. The server connection is dropped,
  /// except while the server has a song loaded and the app controls it: the
  /// media notification keeps showing it and its buttons keep working.
  @override
  void pause() {
    appVisible.value = false;
    if (!_localMode && _provider.status.state != PlayState.stop) return;
    _provider.pause();
  }

  @override
  void resume() {
    appVisible.value = true;
    _provider.resume();
    unawaited(flushScrobbles());
  }

  @override
  Future<void> reconnectNow() => _provider.reconnectNow();

  @override
  Future<void> dispose() async {
    await _nowPlayingSub.cancel();
    await disconnect();
    await mpd.dispose();
    await echo.dispose();
    await local.dispose();
  }

  // ---------------------------------------------------------------------------
  // MusicBackend: player (routed)
  // ---------------------------------------------------------------------------

  @override
  Stream<Track?> get currentSongStream => _songCtrl.stream;
  @override
  Stream<PlaybackStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<List<Track>> get queueStream => _queueCtrl.stream;
  @override
  Track? get currentSong => _player.currentSong;
  @override
  PlaybackStatus get status => _player.status;
  @override
  List<Track> get queue => _player.queue;

  @override
  Future<void> togglePlayPause() => _player.togglePlayPause();
  @override
  Future<void> playAt(int position) => _player.playAt(position);
  @override
  Future<void> playId(int id) => _player.playId(id);
  @override
  Future<void> next() => _player.next();
  @override
  Future<void> previous() => _player.previous();
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setRandom(bool value) => _player.setRandom(value);
  @override
  Future<void> setRepeat(bool value) => _player.setRepeat(value);
  @override
  Future<void> setSingle(bool value) => _player.setSingle(value);
  @override
  Future<void> setConsume(bool value) => _player.setConsume(value);
  @override
  Future<void> setVolume(int volume) => _player.setVolume(volume);
  @override
  Future<void> clearQueue() => _player.clearQueue();
  @override
  Future<void> shuffleQueue() => _player.shuffleQueue();
  @override
  Future<void> removeFromQueue(int id) => _player.removeFromQueue(id);
  @override
  Future<void> moveInQueue(int id, int to) => _player.moveInQueue(id, to);
  @override
  Future<void> addAllToQueue(List<Track> tracks) =>
      _player.addAllToQueue(tracks);
  @override
  Future<void> playNext(List<Track> tracks) => _player.playNext(tracks);
  @override
  Future<void> playNow(Track track) => _player.playNow(track);
  @override
  Future<void> replaceQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) => _player.replaceQueue(tracks, startIndex: startIndex, shuffle: shuffle);

  @override
  Future<void> replaceQueueWithLibrary({bool shuffle = true}) async {
    if (!_localMode) return _provider.replaceQueueWithLibrary(shuffle: shuffle);
    await local.replaceQueue(await allSongs(), shuffle: shuffle);
  }

  @override
  Future<void> setCrossfade(int seconds) => _provider.setCrossfade(seconds);

  @override
  Future<void> loadPlaylist(String name) async {
    if (!_localMode) return _provider.loadPlaylist(name);
    await local.addAllToQueue(await _provider.playlistSongs(name));
  }

  // ---------------------------------------------------------------------------
  // MusicBackend: library (provider)
  // ---------------------------------------------------------------------------

  @override
  Future<List<PlaylistInfo>> listPlaylists() => _provider.listPlaylists();
  @override
  Future<List<Track>> playlistSongs(String name) =>
      _provider.playlistSongs(name);
  @override
  Future<void> addToPlaylist(String name, List<Track> tracks) =>
      _provider.addToPlaylist(name, tracks);
  @override
  Future<void> removeFromPlaylist(String name, int position) =>
      _provider.removeFromPlaylist(name, position);
  @override
  Future<void> moveInPlaylist(String name, int from, int to) =>
      _provider.moveInPlaylist(name, from, to);
  @override
  Future<void> renamePlaylist(String name, String newName) =>
      _provider.renamePlaylist(name, newName);
  @override
  Future<void> deletePlaylist(String name) => _provider.deletePlaylist(name);

  @override
  Future<void> saveQueueAsPlaylist(String name, List<Track> queue) =>
      // MPD's `save` stores the server queue; the phone's queue is added song by song.
      _localMode && _provider.kind == BackendKind.mpd
      ? _provider.addToPlaylist(name, queue)
      : _provider.saveQueueAsPlaylist(name, queue);

  @override
  Future<List<Track>> favorites() => _provider.favorites();
  @override
  Future<void> setFavorite(Track track, bool favorite) =>
      _provider.setFavorite(track, favorite);

  @override
  Future<List<Track>> allSongs() async {
    if (_provider.isConnected ||
        _provider.connectionStatus == BackendConnectionStatus.reconnecting) {
      return _provider.allSongs();
    }
    // Offline: what can actually be played.
    final cached = await _provider.allSongs();
    final known = {for (final t in cached) t.file};
    return [
      ...cached.where((t) => downloads.containsKey(t.file)),
      for (final d in await _store?.downloads() ?? const <DownloadRecord>[])
        if (!known.contains(d.track.file)) d.track,
    ];
  }

  @override
  Future<List<Track>> search(String query, {int limit = 200}) =>
      _provider.search(query, limit: limit);
  @override
  Future<ServerStats?> stats() => _provider.stats();
  @override
  Future<List<OutputInfo>> outputs() => _provider.outputs();
  @override
  Future<void> setOutputEnabled(int id, bool enabled) =>
      _provider.setOutputEnabled(id, enabled);
  @override
  Future<void> updateDatabase({bool full = false}) =>
      _provider.updateDatabase(full: full);
  @override
  Future<Uint8List?> fetchCoverArt(Track track) =>
      _provider.fetchCoverArt(track);
  @override
  Future<ServerLyrics?> lyrics(Track track) => _provider.lyrics(track);
  @override
  Uri? streamUri(Track track) => _provider.streamUri(track);
  @override
  Map<String, String> get httpHeaders => _provider.httpHeaders;
  @override
  Future<bool> submitScrobbles(List<Map<String, dynamic>> scrobbles) =>
      _provider.submitScrobbles(scrobbles);
}
