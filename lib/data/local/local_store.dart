import 'dart:convert';

import 'package:echo_mpd/data/backend/models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// A downloaded audio file.
class DownloadRecord {
  const DownloadRecord({
    required this.track,
    required this.path,
    required this.size,
    required this.createdAt,
  });

  final Track track;
  final String path;
  final int size;
  final DateTime createdAt;
}

/// On-device data for one server: the synced library (Echo), downloads and
/// plays waiting to be reported.
class LocalStore {
  LocalStore._(this._db, this.serverKey);

  final Database _db;
  final String serverKey;

  static Future<LocalStore> open(String serverKey) async {
    final safe = serverKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = p.join(await getDatabasesPath(), 'echo_$safe.db');
    final db = await openDatabase(
      path,
      version: 2,
      onUpgrade: (db, from, _) async {
        if (from < 2) {
          await db.execute('ALTER TABLE playlists ADD COLUMN rules TEXT');
        }
      },
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE tracks (file TEXT PRIMARY KEY, echo_id INTEGER UNIQUE, json TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE playlists (echo_id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
          'track_ids TEXT NOT NULL, updated_at INTEGER NOT NULL, rules TEXT)',
        );
        await db.execute(
          'CREATE TABLE favorites (echo_id INTEGER PRIMARY KEY, pos INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE downloads (file TEXT PRIMARY KEY, path TEXT NOT NULL, size INTEGER NOT NULL, '
          'created_at INTEGER NOT NULL, json TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE scrobbles (id TEXT PRIMARY KEY, json TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
      },
    );
    return LocalStore._(db, serverKey);
  }

  Future<void> close() => _db.close();

  // ---- meta ------------------------------------------------------------------

  Future<String?> getMeta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) => _db.insert('meta', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  // ---- library (Echo sync) -----------------------------------------------------

  /// Applies an `/api/sync` response.
  Future<void> applySync(Map<String, dynamic> sync) async {
    await _db.transaction((tx) async {
      if (sync['full'] == true) {
        await tx.delete('tracks');
        await tx.delete('playlists');
      }
      final deleted = (sync['deleted'] as Map?) ?? const {};
      for (final id in (deleted['tracks'] as List? ?? const [])) {
        await tx.delete('tracks', where: 'echo_id = ?', whereArgs: [id]);
      }
      for (final id in (deleted['playlists'] as List? ?? const [])) {
        await tx.delete('playlists', where: 'echo_id = ?', whereArgs: [id]);
      }
      final batch = tx.batch();
      for (final raw in (sync['tracks'] as List? ?? const [])) {
        final t = Track.fromEcho(raw as Map<String, dynamic>);
        // A file may have been replaced by a new id at the same path.
        batch.delete(
          'tracks',
          where: 'file = ? OR echo_id = ?',
          whereArgs: [t.file, t.echoId],
        );
        batch.insert('tracks', {
          'file': t.file,
          'echo_id': t.echoId,
          'json': jsonEncode(t.toJson()),
        });
      }
      for (final raw in (sync['playlists'] as List? ?? const [])) {
        final pl = raw as Map<String, dynamic>;
        batch.insert('playlists', {
          'echo_id': pl['id'],
          'name': pl['name'],
          'track_ids': jsonEncode(pl['track_ids'] ?? const []),
          'updated_at': pl['updated_at'] ?? 0,
          'rules': pl['rules'] == null ? null : jsonEncode(pl['rules']),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      batch.delete('favorites');
      var pos = 0;
      for (final id in (sync['favorites'] as List? ?? const [])) {
        batch.insert('favorites', {'echo_id': id, 'pos': pos++});
      }
      await batch.commit(noResult: true);
    });
    final time = sync['server_time'];
    if (time is int) await setMeta('sync_time', '$time');
  }

  Future<int> lastSyncTime() async =>
      int.tryParse(await getMeta('sync_time') ?? '') ?? 0;

  Future<List<Track>> allTracks() async {
    final rows = await _db.query('tracks', columns: ['json']);
    return [
      for (final r in rows)
        Track.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>),
    ];
  }

  Future<bool> hasLibrary() async =>
      (Sqflite.firstIntValue(
            await _db.rawQuery('SELECT COUNT(*) FROM tracks'),
          ) ??
          0) >
      0;

  Future<Map<int, Track>> tracksByEchoId() async {
    final all = await allTracks();
    return {
      for (final t in all)
        if (t.echoId != null) t.echoId!: t,
    };
  }

  Future<List<PlaylistInfo>> playlists() async {
    final rows = await _db.query('playlists', orderBy: 'name COLLATE NOCASE');
    return [
      for (final r in rows)
        PlaylistInfo(
          name: r['name'] as String,
          echoId: r['echo_id'] as int,
          lastModified: DateTime.fromMillisecondsSinceEpoch(
            (r['updated_at'] as int) * 1000,
          ),
          trackCount: (jsonDecode(r['track_ids'] as String) as List).length,
          rules: r['rules'] == null
              ? null
              : PlaylistRules.fromJson(
                  jsonDecode(r['rules'] as String) as Map<String, dynamic>,
                ),
        ),
    ];
  }

  Future<List<int>> playlistTrackIds(String name) async {
    final rows = await _db.query(
      'playlists',
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );
    if (rows.isEmpty) return const [];
    return (jsonDecode(rows.first['track_ids'] as String) as List).cast<int>();
  }

  Future<List<int>> favoriteIds() async {
    final rows = await _db.query('favorites', orderBy: 'pos');
    return [for (final r in rows) r['echo_id'] as int];
  }

  // ---- downloads ------------------------------------------------------------------

  Future<void> addDownload(Track track, String path, int size) =>
      _db.insert('downloads', {
        'file': track.file,
        'path': path,
        'size': size,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'json': jsonEncode(track.withoutQueueInfo.toJson()),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> removeDownload(String file) =>
      _db.delete('downloads', where: 'file = ?', whereArgs: [file]);

  Future<List<DownloadRecord>> downloads() async {
    final rows = await _db.query('downloads', orderBy: 'created_at DESC');
    return [
      for (final r in rows)
        DownloadRecord(
          track: Track.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>,
          ),
          path: r['path'] as String,
          size: r['size'] as int,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r['created_at'] as int,
          ),
        ),
    ];
  }

  // ---- scrobbles -------------------------------------------------------------------

  Future<void> addScrobble(String id, Map<String, dynamic> scrobble) =>
      _db.insert('scrobbles', {
        'id': id,
        'json': jsonEncode(scrobble),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<List<Map<String, dynamic>>> pendingScrobbles({int limit = 200}) async {
    final rows = await _db.query('scrobbles', limit: limit);
    return [
      for (final r in rows)
        jsonDecode(r['json'] as String) as Map<String, dynamic>,
    ];
  }

  Future<int> pendingScrobbleCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COUNT(*) FROM scrobbles'),
      ) ??
      0;

  Future<void> removeScrobbles(Iterable<String> ids) async {
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete('scrobbles', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }
}
