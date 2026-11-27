import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ServerConfig {
  const ServerConfig({required this.host, required this.port});
  final String host;
  final int port;
}

/// Persists user preferences: the MPD server address and the lyrics source.
class SettingsRepository {
  SettingsRepository({Future<SharedPreferences>? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;

  static const _hostKey = 'mpd_ip';
  static const _portKey = 'mpd_port';
  static const _lyricsSourceKey = 'lyrics_source';

  Future<ServerConfig?> loadServer() async {
    final prefs = await _prefs;
    final host = prefs.getString(_hostKey);
    final port = prefs.getInt(_portKey);
    if (host == null || host.isEmpty || port == null || port <= 0) return null;
    return ServerConfig(host: host, port: port);
  }

  Future<void> saveServer(ServerConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(_hostKey, config.host);
    await prefs.setInt(_portKey, config.port);
  }

  Future<void> clearServer() async {
    final prefs = await _prefs;
    await prefs.remove(_hostKey);
    await prefs.remove(_portKey);
  }

  Future<LyricsSource> loadLyricsSource() async {
    final prefs = await _prefs;
    return LyricsSource.fromName(prefs.getString(_lyricsSourceKey));
  }

  Future<void> saveLyricsSource(LyricsSource source) async {
    final prefs = await _prefs;
    await prefs.setString(_lyricsSourceKey, source.name);
  }
}
