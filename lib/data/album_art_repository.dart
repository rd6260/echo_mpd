import 'dart:async';
import 'dart:io';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/service/lastfm_service.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves album covers to local files.
///
/// Lookup order: in-memory → disk cache → Last.fm → MPD (`albumart` /
/// `readpicture`). Requests for the same album are de-duplicated.
class AlbumArtRepository {
  AlbumArtRepository({
    required MpdRepository mpd,
    LastfmService? lastfm,
    http.Client? httpClient,
    Future<Directory> Function()? cacheDirectory,
  }) : _mpd = mpd,
       _lastfm = lastfm ?? LastfmService(),
       _http = httpClient ?? http.Client(),
       _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  final MpdRepository _mpd;
  final LastfmService _lastfm;
  final http.Client _http;
  final Future<Directory> Function() _cacheDirectory;

  final Map<String, Future<File?>> _memory = {};
  final Map<String, File?> _resolved = {};

  /// Last.fm's "no image" placeholder.
  static const _lastfmPlaceholder = '2a96cbd8b46e442fc41c2b86b821562f';

  static String keyFor(MpdSong song) {
    final album = song.hasAlbum ? song.displayAlbum : p.dirname(song.file);
    return '${song.displayAlbumArtist} - $album';
  }

  /// Synchronously returns an already resolved cover, to avoid flicker.
  File? cached(MpdSong song) => _resolved[keyFor(song)];

  bool isResolved(MpdSong song) => _resolved.containsKey(keyFor(song));

  Future<File?> artFor(MpdSong song) {
    final key = keyFor(song);
    return _memory.putIfAbsent(key, () async {
      final file = await _load(song, key);
      if (file == null && !_mpd.isConnected) {
        // Probably a transient failure: allow a retry later.
        _memory.remove(key);
      } else {
        _resolved[key] = file;
      }
      return file;
    });
  }

  Future<Directory> _dir() async {
    final base = await _cacheDirectory();
    final dir = Directory(p.join(base.path, 'album_art'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static String _safeName(String key) {
    final cleaned = key.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
    return cleaned.length > 150 ? cleaned.substring(0, 150) : cleaned;
  }

  Future<File?> _load(MpdSong song, String key) async {
    try {
      final file = File(p.join((await _dir()).path, '${_safeName(key)}.img'));
      if (await file.exists() && await file.length() > 0) return file;

      final bytes =
          await _fromLastfm(song) ?? await _mpd.fetchCoverArt(song.file);
      if (bytes == null || bytes.isEmpty) return null;
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (e) {
      debugPrint('Album art lookup failed for $key: $e');
      return null;
    }
  }

  Future<Uint8List?> _fromLastfm(MpdSong song) async {
    if (!song.hasAlbum) return null;
    try {
      final url = await _lastfm.getLargestAlbumArt(
        song.displayAlbumArtist,
        song.displayAlbum,
      );
      if (url == null || url.isEmpty || url.contains(_lastfmPlaceholder)) {
        return null;
      }
      // Try a higher resolution variant first.
      final candidates = {
        if (url.contains('300x300')) url.replaceAll('300x300', '600x600'),
        url,
      };
      for (final candidate in candidates) {
        final response = await _http
            .get(Uri.parse(candidate))
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          return response.bodyBytes;
        }
      }
    } catch (e) {
      debugPrint('Last.fm art failed: $e');
    }
    return null;
  }

  /// Total size of the on-disk cache in bytes.
  Future<int> cacheSize() async {
    var total = 0;
    try {
      await for (final entity in (await _dir()).list()) {
        if (entity is File) total += await entity.length();
      }
    } catch (_) {}
    return total;
  }

  Future<void> clearCache() async {
    _memory.clear();
    _resolved.clear();
    try {
      final dir = await _dir();
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}
