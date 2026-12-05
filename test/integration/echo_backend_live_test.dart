// Runs EchoBackend + LocalStore against a real Echo Music Daemon.
//
//   ECHO_TEST_PORT=6682 ECHO_TEST_TOKEN=secret flutter test test/integration/echo_backend_live_test.dart
//
// The daemon needs at least 3 tracks. Its queue, playlists, favourites and
// scrobble history are modified (a scrobble is recorded): never point this at
// a server you care about. Playback starts on the daemon's machine.
import 'dart:async';
import 'dart:io';

import 'package:echo_mpd/data/backend/echo_backend.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/local/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _host = Platform.environment['ECHO_TEST_HOST'] ?? '127.0.0.1';
final _port = int.tryParse(Platform.environment['ECHO_TEST_PORT'] ?? '');
final _token = Platform.environment['ECHO_TEST_TOKEN'];

Future<T> _next<T>(Stream<T> stream, bool Function(T) test) =>
    stream.firstWhere(test).timeout(const Duration(seconds: 10));

void main() {
  if (_port == null) {
    test('Echo live tests', () {}, skip: 'set ECHO_TEST_PORT to run');
    return;
  }
  final port = _port!;

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalStore store;
  late EchoBackend echo;

  setUp(() async {
    store = await LocalStore.open(
      'it_${DateTime.now().microsecondsSinceEpoch}',
    );
    echo = EchoBackend();
  });

  tearDown(() async {
    await echo.dispose();
    await store.close();
  });

  test('rejects a wrong token', () async {
    await expectLater(
      echo.connect(host: _host, port: port, token: 'wrong', store: store),
      throwsA(
        isA<BackendException>().having(
          (e) => e.message,
          'message',
          contains('token'),
        ),
      ),
    );
    expect(echo.connectionStatus, BackendConnectionStatus.disconnected);
  });

  test('syncs the library and works with the queue', () async {
    await echo.connect(host: _host, port: port, token: _token, store: store);
    expect(echo.isConnected, isTrue);
    expect(echo.serverVersion, startsWith('Echo '));

    final sw = Stopwatch()..start();
    final all = await echo.allSongs();
    final firstSync = sw.elapsedMilliseconds;
    expect(all.length, greaterThanOrEqualTo(3));
    expect(await store.hasLibrary(), isTrue);
    expect(all.every((t) => t.echoId != null && t.file.isNotEmpty), isTrue);
    expect(all.any((t) => t.coverId != null), isTrue);

    // Incremental sync returns the same library.
    sw.reset();
    final again = await echo.allSongs();
    expect(again.length, all.length);
    // ignore: avoid_print
    print(
      'sync: full ${firstSync}ms, incremental ${sw.elapsedMilliseconds}ms, ${all.length} tracks',
    );

    final picks = all.take(3).toList();
    final queued = _next(echo.queueStream, (q) => q.length == 3);
    final playing = _next(
      echo.currentSongStream,
      (s) => s?.echoId == picks[1].echoId,
    );
    await echo.replaceQueue(picks, startIndex: 1);
    final q = await queued;
    expect([for (final t in q) t.echoId], [for (final t in picks) t.echoId]);
    expect(q.map((t) => t.id).toSet().length, 3, reason: 'distinct queue ids');
    await playing;
    expect(echo.status.state, PlayState.play);
    expect(echo.status.songIndex, 1);

    final paused = _next(echo.statusStream, (s) => s.state == PlayState.pause);
    await echo.togglePlayPause();
    await paused;

    // Move the last entry to the front, then remove it.
    final last = echo.queue.last;
    final moved = _next(echo.queueStream, (q) => q.first.id == last.id);
    await echo.moveInQueue(last.id!, 0);
    await moved;
    final removed = _next(echo.queueStream, (q) => q.length == 2);
    await echo.removeFromQueue(last.id!);
    await removed;

    final modes = _next(echo.statusStream, (s) => s.repeat);
    await echo.setRepeat(true);
    await modes;
    await echo.setRepeat(false);
    await echo.stop();
  });

  test('playlists, favourites, covers, lyrics, streaming, scrobbles', () async {
    await echo.connect(host: _host, port: port, token: _token, store: store);
    final all = await echo.allSongs();
    final picks = all.take(3).toList();
    final name = 'it-${DateTime.now().millisecondsSinceEpoch}';

    await echo.addToPlaylist(name, picks.take(2).toList());
    await echo.addToPlaylist(name, [picks[2]]);
    expect((await echo.listPlaylists()).map((p) => p.name), contains(name));
    expect(
      [for (final t in await echo.playlistSongs(name)) t.echoId],
      [for (final t in picks) t.echoId],
    );
    await echo.moveInPlaylist(name, 2, 0);
    await echo.removeFromPlaylist(name, 1);
    expect(
      [for (final t in await echo.playlistSongs(name)) t.echoId],
      [picks[2].echoId, picks[1].echoId],
    );
    await echo.renamePlaylist(name, '$name-x');
    await echo.deletePlaylist('$name-x');
    expect(
      (await echo.listPlaylists()).map((p) => p.name),
      isNot(contains('$name-x')),
    );

    final fav = picks.first;
    final wasFavorite = (await echo.favorites()).any(
      (t) => t.echoId == fav.echoId,
    );
    await echo.setFavorite(fav, true);
    expect((await echo.favorites()).map((t) => t.echoId), contains(fav.echoId));
    if (!wasFavorite) {
      await echo.setFavorite(fav, false);
      expect(
        (await echo.favorites()).map((t) => t.echoId),
        isNot(contains(fav.echoId)),
      );
    }

    final withCover = all.firstWhere((t) => t.coverId != null);
    final art = await echo.fetchCoverArt(withCover);
    expect(art, isNotNull);
    expect(art!.sublist(0, 2), [0xFF, 0xD8], reason: 'JPEG');

    final lyrics = await echo.lyrics(withCover);
    expect(lyrics, isNotNull);
    expect(lyrics!.source, isNotEmpty);

    // Ranged stream request, as players make them.
    final uri = echo.streamUri(picks.first)!;
    final resp = await http.get(
      uri,
      headers: {...echo.httpHeaders, 'Range': 'bytes=0-1023'},
    );
    expect(resp.statusCode, 206);
    expect(resp.bodyBytes.length, 1024);

    // A play made on the phone while offline, reported twice (idempotent).
    final id = 'it-${DateTime.now().microsecondsSinceEpoch}';
    final scrobble = {
      'id': id,
      'track_id': picks.first.echoId,
      'title': picks.first.displayTitle,
      'artist': picks.first.displayArtist,
      'duration_ms': picks.first.length.inMilliseconds,
      'played_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3600,
    };
    expect(await echo.submitScrobbles([scrobble]), isTrue);
    expect(await echo.submitScrobbles([scrobble]), isTrue);
    final history = await http.get(
      Uri.parse('http://$_host:$port/api/scrobbles?limit=20'),
      headers: echo.httpHeaders,
    );
    expect(RegExp(id).allMatches(history.body).length, 1);
  });

  test('rule-based playlists', () async {
    await echo.connect(host: _host, port: port, token: _token, store: store);
    final all = await echo.allSongs();
    final target = all.first;
    final name = 'it-rules-${DateTime.now().millisecondsSinceEpoch}';
    // Matches exactly one track: its path, as a literal regular expression.
    final rules = PlaylistRules(
      conditions: [
        RuleCondition(
          field: RuleField.path,
          op: RuleOp.matches,
          value: '^${RegExp.escape(target.file)}\$',
          caseSensitive: true,
        ),
      ],
    );

    final preview = await echo.previewRules(rules);
    expect(preview.trackCount, 1);
    expect(preview.tracks.single.echoId, target.echoId);

    await expectLater(
      echo.previewRules(
        const PlaylistRules(
          conditions: [
            RuleCondition(
              field: RuleField.title,
              op: RuleOp.matches,
              value: '(',
            ),
          ],
        ),
      ),
      throwsA(
        isA<BackendException>().having(
          (e) => e.message,
          'message',
          contains('invalid regular expression'),
        ),
      ),
    );

    final created = await echo.createRulePlaylist(name, rules);
    expect(created.rules, rules);
    expect(created.trackCount, 1);
    final listed = (await echo.listPlaylists()).firstWhere(
      (p) => p.name == name,
    );
    expect(listed.isRuleBased, isTrue);
    expect(
      [for (final t in await echo.playlistSongs(name)) t.echoId],
      [target.echoId],
    );

    // Its tracks can't be edited by hand.
    await expectLater(
      echo.addToPlaylist(name, [all[1]]),
      throwsA(
        isA<BackendException>().having(
          (e) => e.message,
          'message',
          contains('rule-based'),
        ),
      ),
    );

    // The offline copy keeps the rules.
    await echo.sync();
    final offline = (await store.playlists()).firstWhere((p) => p.name == name);
    expect(offline.rules, rules);
    expect(await store.playlistTrackIds(name), [target.echoId]);

    // New rules (no condition, the first two tracks by id) and a new name.
    final edited = await echo.updateRulePlaylist(
      name,
      rules: const PlaylistRules(sort: RuleField.addedAt, limit: 2),
      newName: '$name-2',
    );
    expect(edited.name, '$name-2');
    expect(edited.trackCount, 2);
    await echo.deletePlaylist('$name-2');
  });

  test('goes offline with a synced library and comes back', () async {
    // Fill the store first.
    await echo.connect(host: _host, port: port, token: _token, store: store);
    final all = await echo.allSongs();
    await echo.disconnect();

    // Point at a port nothing listens on.
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = dead.port;
    await dead.close();

    final offline = EchoBackend(timeout: const Duration(seconds: 2));
    try {
      final key = 'it_offline_${DateTime.now().microsecondsSinceEpoch}';
      final s2 = await LocalStore.open(key);
      await s2.applySync({
        'full': true,
        'server_time': 1,
        'tracks': [for (final t in all.take(5)) _echoJson(t)],
        'playlists': const [],
        'favorites': const [],
      });
      await offline.connect(host: '127.0.0.1', port: deadPort, store: s2);
      expect(offline.connectionStatus, BackendConnectionStatus.offline);
      expect((await offline.allSongs()).length, 5);
      expect(await offline.search(all.first.displayTitle), isNotEmpty);
      expect(
        await offline.submitScrobbles([
          {'id': 'x'},
        ]),
        isFalse,
      );
      await offline.disconnect();
      await s2.close();
    } finally {
      await offline.dispose();
    }

    // With no cached data, an unreachable server is an error.
    final empty = EchoBackend(timeout: const Duration(seconds: 2));
    final s3 = await LocalStore.open(
      'it_empty_${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await expectLater(
        empty.connect(host: '127.0.0.1', port: deadPort, store: s3),
        throwsA(isA<BackendException>()),
      );
    } finally {
      await empty.dispose();
      await s3.close();
    }
  });
}

/// The daemon's JSON for a track, as far as the store needs it.
Map<String, dynamic> _echoJson(Track t) => {
  'id': t.echoId,
  'path': t.file,
  'title': t.title,
  'artist': t.artist,
  'album': t.album,
  'album_artist': t.albumArtist,
  'duration_ms': t.length.inMilliseconds,
};
