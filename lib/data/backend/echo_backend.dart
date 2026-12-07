import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/local/local_store.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';

/// [MusicBackend] for the Echo Music Daemon (HTTP + WebSocket API).
///
/// The library is mirrored into a [LocalStore] through `/api/sync`, so it can be
/// browsed (and downloaded tracks played) while the server is unreachable.
class EchoBackend implements MusicBackend {
  EchoBackend({http.Client? client, this.timeout = const Duration(seconds: 10)})
    : _http = client ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  String? _host;
  int? _port;
  String? _token;
  LocalStore? _store;
  String? _version;
  Map<String, dynamic>? _info;

  LocalStore? get store => _store;
  Map<String, dynamic>? get info => _info;

  final _connCtrl = StreamController<BackendConnectionStatus>.broadcast();
  final _songCtrl = StreamController<Track?>.broadcast();
  final _statusCtrl = StreamController<PlaybackStatus>.broadcast();
  final _queueCtrl = StreamController<List<Track>>.broadcast();
  final _changesCtrl = StreamController<Set<BackendChange>>.broadcast();

  BackendConnectionStatus _conn = BackendConnectionStatus.disconnected;
  Track? _current;
  PlaybackStatus _status = const PlaybackStatus();
  List<Track> _queue = const [];
  int _queueVersion = -1;

  IOWebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  int _attempt = 0;
  int _session = 0;
  bool _paused = false;
  Map<String, int> _playlistIds = {};

  // ---------------------------------------------------------------------------
  // Connection
  // ---------------------------------------------------------------------------

  /// Connects to the daemon. When it is unreachable but a synced library exists,
  /// enters offline mode (and keeps retrying) instead of throwing.
  Future<void> connect({
    required String host,
    required int port,
    String? token,
    required LocalStore store,
  }) async {
    await disconnect();
    _host = host;
    _port = port;
    _token = (token == null || token.isEmpty) ? null : token;
    _store = store;
    _setConn(BackendConnectionStatus.connecting);
    try {
      await _open();
    } catch (e) {
      final cached =
          await _store!.hasLibrary() || (await _store!.downloads()).isNotEmpty;
      if (e is BackendException && e.message.contains('token')) {
        await _closeStore();
        _setConn(BackendConnectionStatus.disconnected);
        rethrow;
      }
      if (!cached) {
        await _closeStore();
        _host = null;
        _setConn(BackendConnectionStatus.disconnected);
        rethrow;
      }
      debugPrint('Echo: offline ($e)');
      _setConn(BackendConnectionStatus.offline);
      _scheduleReconnect();
    }
  }

  /// The store belongs to the caller; just stop using it.
  Future<void> _closeStore() async => _store = null;

  Future<void> _open() async {
    final session = ++_session;
    final info = await _get('/info') as Map<String, dynamic>;
    if (session != _session) return;
    _info = info;
    _version = 'Echo ${info['version']} (API ${info['api_version']})';
    _status = _copyStatus(updating: (info['scan'] as Map?)?['running'] == true);
    _attempt = 0;
    await _refreshStatus();
    await _refreshQueue();
    if (session != _session) return;
    _openSocket(session);
    _setConn(BackendConnectionStatus.connected);
    _changesCtrl.add(BackendChange.values.toSet());
  }

  void _openSocket(int session) {
    final uri = _uri(
      '/events',
    ).replace(scheme: _uri('/events').scheme == 'https' ? 'wss' : 'ws');
    final ws = IOWebSocketChannel.connect(
      uri,
      headers: httpHeaders,
      pingInterval: const Duration(seconds: 25),
    );
    _ws = ws;
    _wsSub = ws.stream.listen(
      (msg) => _onEvent(session, msg),
      onDone: () => _lost(session, 'event socket closed'),
      onError: (Object e) => _lost(session, e),
      cancelOnError: true,
    );
  }

  void _onEvent(int session, dynamic msg) {
    if (session != _session || msg is! String) return;
    final Map<String, dynamic> ev;
    try {
      ev = jsonDecode(msg) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (ev['type']) {
      case 'player':
        _applyStatus(ev['data'] as Map<String, dynamic>);
        _changesCtrl.add({
          BackendChange.player,
          BackendChange.options,
          BackendChange.mixer,
        });
      case 'queue':
        final v = (ev['data'] as Map?)?['version'];
        if (v != _queueVersion) _refreshQueue();
        _changesCtrl.add({BackendChange.queue});
      case 'library':
        _changesCtrl.add({BackendChange.database});
      case 'playlists':
        _changesCtrl.add({BackendChange.playlists});
      case 'favorites':
        _changesCtrl.add({BackendChange.favorites});
      case 'scan':
        final running = (ev['data'] as Map?)?['running'] == true;
        _status = _copyStatus(updating: running);
        _statusCtrl.add(_status);
        _changesCtrl.add({BackendChange.update});
      case 'resync':
        _refreshStatus();
        _refreshQueue();
        _changesCtrl.add(BackendChange.values.toSet());
    }
  }

  void _lost(int session, Object error) {
    if (session != _session || _paused || _host == null) return;
    debugPrint('Echo: connection lost: $error');
    _invalidate();
    _setConn(BackendConnectionStatus.reconnecting);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_paused || _host == null || _reconnectTimer != null) return;
    final seconds = (2 << _attempt.clamp(0, 4)).clamp(2, 30);
    _attempt++;
    _reconnectTimer = Timer(Duration(seconds: seconds), () async {
      _reconnectTimer = null;
      if (_paused || _host == null) return;
      try {
        await _open();
      } catch (e) {
        _scheduleReconnect();
      }
    });
  }

  void _invalidate() {
    _session++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    _ws?.sink.close();
    _ws = null;
  }

  void _setConn(BackendConnectionStatus s) {
    if (_conn == s) return;
    _conn = s;
    if (!_connCtrl.isClosed) _connCtrl.add(s);
  }

  @override
  Future<void> reconnectNow() async {
    if (_host == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      await _open();
    } catch (_) {
      _scheduleReconnect();
      rethrow;
    }
  }

  @override
  void pause() {
    if (_host == null || _paused) return;
    _paused = true;
    _invalidate();
  }

  @override
  void resume() {
    if (_host == null || !_paused) return;
    _paused = false;
    _open().catchError((Object e) {
      _setConn(
        _conn == BackendConnectionStatus.offline
            ? BackendConnectionStatus.offline
            : BackendConnectionStatus.reconnecting,
      );
      _scheduleReconnect();
    });
  }

  @override
  Future<void> disconnect() async {
    _invalidate();
    _host = null;
    _port = null;
    _paused = false;
    _current = null;
    _status = const PlaybackStatus();
    _queue = const [];
    _playlistIds = {};
    await _closeStore();
    _setConn(BackendConnectionStatus.disconnected);
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _connCtrl.close();
    await _songCtrl.close();
    await _statusCtrl.close();
    await _queueCtrl.close();
    await _changesCtrl.close();
    _http.close();
  }

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  Uri _uri(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: _host,
    port: _port,
    path: '/api$path',
    queryParameters: query,
  );

  @override
  Map<String, String> get httpHeaders =>
      _token == null ? const {} : {'Authorization': 'Bearer $_token'};

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    if (_host == null) throw const BackendException('Not connected');
    final req = http.Request(method, _uri(path, query))
      ..headers.addAll(httpHeaders);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response resp;
    try {
      resp = await http.Response.fromStream(
        await _http.send(req).timeout(timeout),
      );
    } on TimeoutException {
      throw const BackendException('The server did not answer in time');
    } on SocketException catch (e) {
      throw BackendException('Cannot reach the server (${e.message})');
    } on http.ClientException catch (e) {
      throw BackendException('Connection problem: ${e.message}');
    }
    final text = utf8.decode(resp.bodyBytes);
    dynamic json;
    try {
      json = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      json = null;
    }
    if (resp.statusCode == 401) {
      throw const BackendException('Missing or invalid token');
    }
    if (resp.statusCode >= 400) {
      final msg = json is Map ? json['error']?.toString() : null;
      throw BackendException(msg ?? 'Server error ${resp.statusCode}');
    }
    return json;
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) =>
      _send('GET', path, query: query);
  Future<dynamic> _post(String path, [Object? body]) =>
      _send('POST', path, body: body ?? const {});

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  PlaybackStatus _copyStatus({bool? updating}) => PlaybackStatus(
    state: _status.state,
    songIndex: _status.songIndex,
    songId: _status.songId,
    elapsed: _status.elapsed,
    duration: _status.duration,
    random: _status.random,
    repeat: _status.repeat,
    single: _status.single,
    consume: _status.consume,
    volume: _status.volume,
    updating: updating ?? _status.updating,
  );

  void _applyStatus(Map<String, dynamic> s) {
    final track = s['track'] is Map
        ? Track.fromEcho(
            s['track'] as Map<String, dynamic>,
          ).copyWith(id: s['qid'] as int?, pos: s['index'] as int?)
        : null;
    final audio = s['audio_output'] == true;
    _status = PlaybackStatus(
      state: switch (s['state']) {
        'play' => PlayState.play,
        'pause' => PlayState.pause,
        _ => PlayState.stop,
      },
      songIndex: s['index'] as int?,
      songId: s['qid'] as int?,
      elapsed: Duration(milliseconds: (s['position_ms'] as int?) ?? 0),
      duration: Duration(milliseconds: (s['duration_ms'] as int?) ?? 0),
      random: s['random'] == true,
      repeat: s['repeat'] == true,
      single: s['single'] == true,
      consume: s['consume'] == true,
      volume: audio ? s['volume'] as int? : null,
      updating: _status.updating,
    );
    if (track != _current) {
      _current = track;
      _songCtrl.add(track);
    }
    _statusCtrl.add(_status);
  }

  Future<void> _refreshStatus() async {
    try {
      _applyStatus(await _get('/player') as Map<String, dynamic>);
    } on BackendException catch (e) {
      debugPrint('Echo: status: $e');
    }
  }

  Future<void> _refreshQueue() async {
    try {
      final q = await _get('/queue') as Map<String, dynamic>;
      _queueVersion = (q['version'] as int?) ?? -1;
      final items = (q['items'] as List).cast<Map<String, dynamic>>();
      _queue = List.unmodifiable([
        for (var i = 0; i < items.length; i++)
          Track.fromEcho(
            items[i],
          ).copyWith(id: items[i]['qid'] as int?, pos: i),
      ]);
      _queueCtrl.add(_queue);
    } on BackendException catch (e) {
      debugPrint('Echo: queue: $e');
    }
  }

  @override
  BackendKind get kind => BackendKind.echo;

  @override
  BackendCapabilities get capabilities => const BackendCapabilities(
    serverLyrics: true,
    streaming: true,
    fullRescan: true,
    scrobbleSync: true,
    rulePlaylists: true,
  );

  /// Whether the daemon has an audio output (can play in remote mode).
  bool get hasAudioOutput => _info?['audio_output'] == true;

  @override
  Stream<BackendConnectionStatus> get connectionStatusStream =>
      _connCtrl.stream;
  @override
  BackendConnectionStatus get connectionStatus => _conn;
  @override
  bool get isConnected => _conn == BackendConnectionStatus.connected;
  @override
  Stream<Set<BackendChange>> get changes => _changesCtrl.stream;
  @override
  Stream<Track?> get currentSongStream => _songCtrl.stream;
  @override
  Stream<PlaybackStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<List<Track>> get queueStream => _queueCtrl.stream;
  @override
  Track? get currentSong => _current;
  @override
  PlaybackStatus get status => _status;
  @override
  List<Track> get queue => _queue;
  @override
  String? get host => _host;
  @override
  int? get port => _port;
  @override
  String? get serverVersion => _version;

  // ---------------------------------------------------------------------------
  // Playback & queue (remote control)
  // ---------------------------------------------------------------------------

  Future<void> _player(String action, [Object? body]) =>
      _post('/player/$action', body);

  List<int> _ids(List<Track> tracks) => [
    for (final t in tracks)
      if (t.echoId != null) t.echoId!,
  ];

  @override
  Future<void> togglePlayPause() => _player('toggle');
  @override
  Future<void> playAt(int position) => _player('play', {'index': position});
  @override
  Future<void> playId(int id) => _player('play', {'qid': id});
  @override
  Future<void> next() => _player('next');
  @override
  Future<void> previous() => _player('previous');
  @override
  Future<void> stop() => _player('stop');
  @override
  Future<void> seek(Duration position) =>
      _player('seek', {'position_ms': position.inMilliseconds});
  @override
  Future<void> setRandom(bool value) => _player('mode', {'random': value});
  @override
  Future<void> setRepeat(bool value) => _player('mode', {'repeat': value});
  @override
  Future<void> setSingle(bool value) => _player('mode', {'single': value});
  @override
  Future<void> setConsume(bool value) => _player('mode', {'consume': value});
  @override
  Future<void> setVolume(int volume) =>
      _player('volume', {'volume': volume.clamp(0, 100)});
  @override
  Future<void> setCrossfade(int seconds) async {}

  @override
  Future<void> clearQueue() => _post('/queue/clear');
  @override
  Future<void> shuffleQueue() => _post('/queue/shuffle');
  @override
  Future<void> removeFromQueue(int id) => _send(
    'DELETE',
    '/queue',
    body: {
      'qids': [id],
    },
  );

  @override
  Future<void> moveInQueue(int id, int to) async {
    final from = _queue.indexWhere((t) => t.id == id);
    if (from < 0) return;
    await _post('/queue/move', {'from': from, 'to': to});
  }

  @override
  Future<void> addAllToQueue(List<Track> tracks) =>
      _post('/queue/add', {'track_ids': _ids(tracks)});

  @override
  Future<void> playNext(List<Track> tracks) =>
      _post('/queue/add', {'track_ids': _ids(tracks), 'position': 'next'});

  @override
  Future<void> playNow(Track track) async {
    final queued = _queue.where((t) => t.echoId == track.echoId).firstOrNull;
    if (queued?.id != null) return playId(queued!.id!);
    if (track.echoId == null) return;
    await _post('/queue/add', {
      'track_ids': [track.echoId],
      'position': 'next',
      'play': true,
    });
  }

  @override
  Future<void> replaceQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    await _post('/queue/add', {
      'track_ids': _ids(tracks),
      'replace': true,
      'play': true,
      'start_index': shuffle ? 0 : startIndex,
      'shuffle': shuffle,
    });
  }

  @override
  Future<void> replaceQueueWithLibrary({bool shuffle = true}) async {
    final all = await allSongs();
    await replaceQueue(all, shuffle: shuffle);
  }

  // ---------------------------------------------------------------------------
  // Playlists & favourites
  // ---------------------------------------------------------------------------

  @override
  Future<List<PlaylistInfo>> listPlaylists() async {
    if (!isConnected) return await _store?.playlists() ?? const [];
    final list = (await _get('/playlists') as List)
        .cast<Map<String, dynamic>>();
    _playlistIds = {for (final p in list) p['name'] as String: p['id'] as int};
    return [for (final p in list) _playlistInfo(p)];
  }

  static PlaylistInfo _playlistInfo(Map<String, dynamic> p) => PlaylistInfo(
    name: p['name'] as String,
    echoId: p['id'] as int,
    trackCount: p['track_count'] as int?,
    lastModified: DateTime.fromMillisecondsSinceEpoch(
      ((p['updated_at'] as int?) ?? 0) * 1000,
    ),
    rules: p['rules'] is Map<String, dynamic>
        ? PlaylistRules.fromJson(p['rules'] as Map<String, dynamic>)
        : null,
  );

  // Rule-based playlists ------------------------------------------------------

  /// What a playlist with [rules] would hold right now.
  /// Raw stats answer for plays from [from] (all time if null): the
  /// server's own play history, or the Last.fm account's with [lastfm].
  /// [range] names the period for Last.fm's charts.
  Future<Map<String, dynamic>> scrobbleStats({
    DateTime? from,
    DateTime? to,
    required String range,
    bool lastfm = false,
    int limit = 10,
  }) async {
    final r = await _get(lastfm ? '/stats/lastfm' : '/stats/scrobbles', {
      'range': range,
      if (from != null) 'from': '${from.millisecondsSinceEpoch ~/ 1000}',
      if (to != null) 'to': '${to.millisecondsSinceEpoch ~/ 1000}',
      'tz': '${DateTime.now().timeZoneOffset.inMinutes}',
      'limit': '$limit',
    });
    return r as Map<String, dynamic>;
  }

  /// "More stats" for the plays in [from] .. [to].
  Future<Map<String, dynamic>> statsDetails({
    DateTime? from,
    DateTime? to,
    bool lastfm = false,
  }) async {
    final r = await _get(
      lastfm ? '/stats/lastfm/details' : '/stats/scrobbles/details',
      {
        if (from != null) 'from': '${from.millisecondsSinceEpoch ~/ 1000}',
        if (to != null) 'to': '${to.millisecondsSinceEpoch ~/ 1000}',
        'tz': '${DateTime.now().timeZoneOffset.inMinutes}',
      },
    );
    return r as Map<String, dynamic>;
  }

  Future<RulePreview> previewRules(
    PlaylistRules rules, {
    int limit = 50,
  }) async {
    final r =
        await _post('/playlists/preview', {
              'rules': rules.toJson(),
              'limit': limit,
            })
            as Map<String, dynamic>;
    return RulePreview(
      trackCount: r['track_count'] as int,
      duration: Duration(milliseconds: r['duration_ms'] as int),
      tracks: [
        for (final t in (r['tracks'] as List))
          Track.fromEcho(t as Map<String, dynamic>),
      ],
    );
  }

  Future<PlaylistInfo> createRulePlaylist(
    String name,
    PlaylistRules rules,
  ) async {
    final p =
        await _post('/playlists', {'name': name, 'rules': rules.toJson()})
            as Map<String, dynamic>;
    _playlistIds[name] = p['id'] as int;
    return _playlistInfo(p);
  }

  /// Changes the rules (and the name) of the playlist called [name].
  Future<PlaylistInfo> updateRulePlaylist(
    String name, {
    required PlaylistRules rules,
    String? newName,
  }) async {
    final id = await _requirePlaylist(name);
    final p =
        await _send(
              'PATCH',
              '/playlists/$id',
              body: {'name': ?newName, 'rules': rules.toJson()},
            )
            as Map<String, dynamic>;
    if (newName != null && newName != name) {
      _playlistIds.remove(name);
      _playlistIds[newName] = id;
    }
    return _playlistInfo(p);
  }

  Future<int?> _playlistId(String name) async {
    if (!_playlistIds.containsKey(name)) await listPlaylists();
    return _playlistIds[name];
  }

  Future<int> _requirePlaylist(String name) async {
    final id = await _playlistId(name);
    if (id == null) throw BackendException('No playlist named "$name"');
    return id;
  }

  @override
  Future<List<Track>> playlistSongs(String name) async {
    if (!isConnected) {
      final byId = await _store?.tracksByEchoId() ?? const {};
      final ids = await _store?.playlistTrackIds(name) ?? const [];
      return [
        for (final id in ids)
          if (byId[id] != null) byId[id]!,
      ];
    }
    final id = await _playlistId(name);
    if (id == null) return const [];
    final p = await _get('/playlists/$id') as Map<String, dynamic>;
    return [
      for (final t in (p['tracks'] as List))
        Track.fromEcho(t as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> addToPlaylist(String name, List<Track> tracks) async {
    final id = await _playlistId(name);
    if (id == null) {
      final created =
          await _post('/playlists', {'name': name, 'track_ids': _ids(tracks)})
              as Map<String, dynamic>;
      _playlistIds[name] = created['id'] as int;
    } else {
      await _post('/playlists/$id/tracks', {'track_ids': _ids(tracks)});
    }
  }

  @override
  Future<void> removeFromPlaylist(String name, int position) async => _send(
    'DELETE',
    '/playlists/${await _requirePlaylist(name)}/tracks',
    body: {
      'positions': [position],
    },
  );

  @override
  Future<void> moveInPlaylist(String name, int from, int to) async => _post(
    '/playlists/${await _requirePlaylist(name)}/move',
    {'from': from, 'to': to},
  );

  @override
  Future<void> renamePlaylist(String name, String newName) async {
    final id = await _requirePlaylist(name);
    await _send('PATCH', '/playlists/$id', body: {'name': newName});
    _playlistIds.remove(name);
    _playlistIds[newName] = id;
  }

  @override
  Future<void> deletePlaylist(String name) async {
    await _send('DELETE', '/playlists/${await _requirePlaylist(name)}');
    _playlistIds.remove(name);
  }

  @override
  Future<void> saveQueueAsPlaylist(String name, List<Track> queue) async {
    final created =
        await _post('/playlists', {'name': name, 'track_ids': _ids(queue)})
            as Map<String, dynamic>;
    _playlistIds[name] = created['id'] as int;
  }

  @override
  Future<void> loadPlaylist(String name) async =>
      _post('/queue/add', {'playlist_id': await _requirePlaylist(name)});

  @override
  Future<List<Track>> favorites() async {
    if (!isConnected) {
      final byId = await _store?.tracksByEchoId() ?? const {};
      final ids = await _store?.favoriteIds() ?? const [];
      return [
        for (final id in ids)
          if (byId[id] != null) byId[id]!,
      ];
    }
    final page =
        await _get('/favorites', {'limit': '100000'}) as Map<String, dynamic>;
    return [
      for (final t in (page['items'] as List))
        Track.fromEcho(t as Map<String, dynamic>),
    ];
  }

  @override
  Future<void> setFavorite(Track track, bool favorite) async {
    if (track.echoId == null) return;
    await _send(
      favorite ? 'PUT' : 'DELETE',
      '/tracks/${track.echoId}/favorite',
    );
  }

  // ---------------------------------------------------------------------------
  // Library
  // ---------------------------------------------------------------------------

  /// Pulls library changes into the local store.
  Future<void> sync() async {
    final store = _store;
    if (store == null || !isConnected) return;
    final since = await store.lastSyncTime();
    final data =
        await _get('/sync', {'since': '$since'}) as Map<String, dynamic>;
    await store.applySync(data);
  }

  @override
  Future<List<Track>> allSongs() async {
    if (isConnected) {
      try {
        await sync();
      } on BackendException catch (e) {
        if (!(await _store?.hasLibrary() ?? false)) rethrow;
        debugPrint('Echo: sync failed, using cached library: $e');
      }
    }
    return await _store?.allTracks() ?? const [];
  }

  @override
  Future<List<Track>> search(String query, {int limit = 200}) async {
    if (!isConnected) {
      final q = query.toLowerCase();
      final all = await _store?.allTracks() ?? const <Track>[];
      return all
          .where(
            (t) => '${t.title} ${t.artist} ${t.album} ${t.albumArtist}'
                .toLowerCase()
                .contains(q),
          )
          .take(limit)
          .toList();
    }
    final r =
        await _get('/search', {'q': query, 'limit': '$limit'})
            as Map<String, dynamic>;
    return [
      for (final t in (r['tracks'] as List))
        Track.fromEcho(t as Map<String, dynamic>),
    ];
  }

  @override
  Future<ServerStats?> stats() async {
    if (!isConnected) return null;
    try {
      _info = await _get('/info') as Map<String, dynamic>;
    } on BackendException {
      return null;
    }
    final s = (_info!['stats'] as Map?) ?? const {};
    final finished = (_info!['scan'] as Map?)?['finished_at'] as int?;
    return ServerStats(
      artists: s['artists'] as int?,
      albums: s['albums'] as int?,
      songs: s['tracks'] as int?,
      playtime: Duration(milliseconds: (s['duration_ms'] as int?) ?? 0),
      lastUpdate: finished == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(finished * 1000),
    );
  }

  @override
  Future<List<OutputInfo>> outputs() async => const [];
  @override
  Future<void> setOutputEnabled(int id, bool enabled) async {}

  @override
  Future<void> updateDatabase({bool full = false}) =>
      _post('/library/scan', {'full': full});

  @override
  Future<Uint8List?> fetchCoverArt(Track track) async {
    if (_host == null) return null;
    final Uri uri;
    if (track.coverId != null) {
      uri = _uri('/covers/${track.coverId}', {'size': 'medium'});
    } else if (track.echoId != null) {
      uri = _uri('/tracks/${track.echoId}/cover', {'size': 'medium'});
    } else {
      return null;
    }
    try {
      final resp = await _http.get(uri, headers: httpHeaders).timeout(timeout);
      return resp.statusCode == 200 && resp.bodyBytes.isNotEmpty
          ? resp.bodyBytes
          : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ServerLyrics?> lyrics(Track track) async {
    if (track.echoId == null || !isConnected) return null;
    final l =
        await _get('/tracks/${track.echoId}/lyrics') as Map<String, dynamic>;
    return ServerLyrics(
      source: l['source'] as String? ?? 'none',
      synced: l['synced'] == true,
      lines: [
        for (final line in (l['lines'] as List? ?? const []))
          ((line as Map)['time_ms'] as int, line['text'] as String),
      ],
      plain: l['plain'] as String?,
    );
  }

  @override
  Uri? streamUri(Track track) {
    if (_host == null || track.echoId == null) return null;
    return _uri('/tracks/${track.echoId}/stream', {
      if (_token != null) 'token': _token!,
    });
  }

  @override
  Future<bool> submitScrobbles(List<Map<String, dynamic>> scrobbles) async {
    if (!isConnected || scrobbles.isEmpty) return false;
    await _post('/scrobbles', {
      'client': 'echo-android',
      'scrobbles': scrobbles,
    });
    return true;
  }

  /// Tells the daemon (and through it Last.fm) what the phone is playing.
  /// "Continue on the server": plays [queue] from [index] at [position],
  /// continuing the play that began at [startedAt] (scrobbled once).
  Future<void> handoff(
    List<Track> queue, {
    required int index,
    required Duration position,
    required bool play,
    DateTime? startedAt,
    Duration listened = Duration.zero,
    bool counted = false,
    ({bool random, bool repeat, bool single, bool consume})? modes,
  }) async {
    final current = queue[index];
    final tracks = queue.where((t) => t.echoId != null).toList();
    final at = tracks.indexWhere((t) => identical(t, current));
    if (at < 0) {
      throw const BackendException('This song is not on the server');
    }
    await _post('/player/handoff', {
      'track_ids': [for (final t in tracks) t.echoId],
      'index': at,
      'position_ms': position.inMilliseconds,
      'play': play,
      if (startedAt != null)
        'carry': {
          'started_at': startedAt.millisecondsSinceEpoch ~/ 1000,
          'played_ms': listened.inMilliseconds,
          'counted': counted,
        },
      if (modes != null)
        'modes': {
          'random': modes.random,
          'repeat': modes.repeat,
          'single': modes.single,
          'consume': modes.consume,
        },
    });
  }

  /// "Continue on phone": the server pauses and hands over where it was and
  /// the current play so far (which the phone finishes and scrobbles).
  Future<Map<String, dynamic>> release() async =>
      (await _post('/player/release')) as Map<String, dynamic>;

  Future<void> nowPlaying(Track track) async {
    if (!isConnected) return;
    await _post('/scrobbles/now-playing', {
      if (track.echoId != null) 'track_id': track.echoId,
      'title': track.displayTitle,
      'artist': track.displayArtist,
      if (track.hasAlbum) 'album': track.displayAlbum,
      'duration_ms': track.length.inMilliseconds,
    });
  }

  /// Last.fm status on the daemon.
  Future<Map<String, dynamic>?> lastfmStatus() async {
    if (!isConnected) return null;
    try {
      return await _get('/lastfm') as Map<String, dynamic>;
    } on BackendException {
      return null;
    }
  }
}
