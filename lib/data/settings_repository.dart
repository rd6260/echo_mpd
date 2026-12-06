import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ServerConfig extends Equatable {
  const ServerConfig({
    required this.host,
    required this.port,
    this.kind = BackendKind.mpd,
    this.token,
    this.httpBaseUrl,
  });

  final BackendKind kind;
  final String host;
  final int port;

  /// Echo: API token, if the daemon requires one.
  final String? token;

  /// MPD: URL the music directory is served at over HTTP (for local playback).
  final String? httpBaseUrl;

  @override
  List<Object?> get props => [kind, host, port, token, httpBaseUrl];
}

/// Persists user preferences: the server, local/remote playback and the lyrics source.
class SettingsRepository {
  SettingsRepository({Future<SharedPreferences>? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;

  static const _hostKey = 'mpd_ip';
  static const _portKey = 'mpd_port';
  static const _kindKey = 'server_kind';
  static const _tokenKey = 'server_token';
  static const _httpBaseKey = 'mpd_http_base';
  static const _localModeKey = 'local_playback';
  static const _lyricsSourceKey = 'lyrics_source';
  static const _tabOrderKey = 'tab_order';

  Future<ServerConfig?> loadServer() async {
    final prefs = await _prefs;
    final host = prefs.getString(_hostKey);
    final port = prefs.getInt(_portKey);
    if (host == null || host.isEmpty || port == null || port <= 0) return null;
    return ServerConfig(
      host: host,
      port: port,
      kind: BackendKind.fromName(prefs.getString(_kindKey)),
      token: prefs.getString(_tokenKey),
      httpBaseUrl: prefs.getString(_httpBaseKey),
    );
  }

  Future<void> saveServer(ServerConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(_hostKey, config.host);
    await prefs.setInt(_portKey, config.port);
    await prefs.setString(_kindKey, config.kind.name);
    await _setOrRemove(prefs, _tokenKey, config.token);
    await _setOrRemove(prefs, _httpBaseKey, config.httpBaseUrl);
  }

  Future<void> _setOrRemove(
    SharedPreferences prefs,
    String key,
    String? value,
  ) => value == null || value.isEmpty
      ? prefs.remove(key)
      : prefs.setString(key, value);

  Future<void> clearServer() async {
    final prefs = await _prefs;
    for (final k in [_hostKey, _portKey, _kindKey, _tokenKey, _httpBaseKey]) {
      await prefs.remove(k);
    }
  }

  Future<bool> loadLocalMode() async =>
      (await _prefs).getBool(_localModeKey) ?? false;

  Future<void> saveLocalMode(bool value) async =>
      (await _prefs).setBool(_localModeKey, value);

  Future<LyricsSource> loadLyricsSource() async {
    final prefs = await _prefs;
    return LyricsSource.fromName(prefs.getString(_lyricsSourceKey));
  }

  Future<void> saveLyricsSource(LyricsSource source) async {
    final prefs = await _prefs;
    await prefs.setString(_lyricsSourceKey, source.name);
  }

  /// Tab names in the order chosen, or null for the default order.
  Future<List<String>?> loadTabOrder() async =>
      (await _prefs).getStringList(_tabOrderKey);

  Future<void> saveTabOrder(List<String> names) async =>
      (await _prefs).setStringList(_tabOrderKey, names);
}
