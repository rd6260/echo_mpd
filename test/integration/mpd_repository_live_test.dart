// Runs MpdRepository against a real MPD server.
//
//   MPD_TEST_PORT=6611 flutter test test/integration
//
// The server must have at least 3 songs in its database, and its queue and
// stored playlists will be modified. Never point this at a server you care
// about.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final _host = Platform.environment['MPD_TEST_HOST'] ?? '127.0.0.1';
final _port = int.tryParse(Platform.environment['MPD_TEST_PORT'] ?? '');

Future<T> _next<T>(Stream<T> stream, bool Function(T) test) =>
    stream.firstWhere(test).timeout(const Duration(seconds: 10));

/// Forwards TCP traffic so tests can cut connections on demand.
class _Proxy {
  late final ServerSocket _server;
  final _sockets = <Socket>[];
  int connections = 0;

  int get port => _server.port;

  Future<void> start(String host, int port) async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((client) async {
      final upstream = await Socket.connect(host, port);
      _sockets.addAll([client, upstream]);
      connections++;
      client.listen(upstream.add, onDone: upstream.destroy, onError: (_) {});
      upstream.listen(client.add, onDone: client.destroy, onError: (_) {});
    });
  }

  void dropAll() {
    for (final s in _sockets) {
      s.destroy();
    }
    _sockets.clear();
  }

  Future<void> close() async {
    dropAll();
    await _server.close();
  }
}

void main() {
  late MpdRepository repo;

  setUp(() async {
    repo = MpdRepository();
    await repo.connect(host: _host, port: _port!);
    await repo.clearQueue();
    await repo.setRandom(false);
    await repo.setRepeat(false);
  });

  tearDown(() async {
    await repo.stop();
    await repo.dispose();
  });

  test('connects and loads the library in pages', () async {
    expect(repo.isConnected, isTrue);
    expect(repo.protocolVersion, isNotNull);
    final all = await repo.allSongs();
    expect(all.length, greaterThanOrEqualTo(3));
    final paged = await repo.allSongs(pageSize: 2);
    expect(paged.map((s) => s.file).toSet(), all.map((s) => s.file).toSet());
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('queue + playback changes arrive through the idle loop', () async {
    final songs = (await repo.allSongs()).take(3).map((s) => s.file).toList();

    final queued = _next(repo.queueStream, (q) => q.length == 3);
    final playing = _next(repo.statusStream, (s) => s.state == MpdState.play);
    final current = _next(repo.currentSongStream, (s) => s?.file == songs[1]);
    await repo.replaceQueue(songs, startIndex: 1);
    await Future.wait([queued, playing, current]);
    expect(repo.queue.map((s) => s.file), songs);

    final paused = _next(repo.statusStream, (s) => s.state == MpdState.pause);
    await repo.togglePlayPause();
    await paused;

    final seeked = _next(repo.statusStream, (s) => (s.elapsed ?? 0) >= 9.5);
    await repo.seek(const Duration(seconds: 10));
    await seeked;

    final random = _next(repo.statusStream, (s) => s.random == true);
    await repo.setRandom(true);
    await random;
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('playNow / playNext / remove / move', () async {
    final files = (await repo.allSongs()).take(3).toList();
    await repo.addToQueue(files[0].file);
    await _next(repo.queueStream, (q) => q.length == 1);

    // Not queued yet: gets added and played.
    final nowPlaying = _next(
      repo.currentSongStream,
      (s) => s?.file == files[1].file,
    );
    await repo.playNow(files[1]);
    await nowPlaying;

    await repo.playNext(files[2].file);
    final q = await _next(repo.queueStream, (q) => q.length == 3);
    // Inserted right after the current song (index 1).
    expect(q[2].file, files[2].file);

    await repo.moveInQueue(q[2].id!, 0);
    final moved = await _next(
      repo.queueStream,
      (q) => q.first.file == files[2].file,
    );
    await repo.removeFromQueue(moved.first.id!);
    await _next(repo.queueStream, (q) => q.length == 2);
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('stored playlists round trip', () async {
    const name = 'echo_test_list';
    await repo.deletePlaylist(name).catchError((_) {});
    final files = (await repo.allSongs()).take(2).toList();

    final changed = _next(
      repo.changes,
      (c) => c.contains(MpdSubsystem.storedPlaylist),
    );
    await repo.addToPlaylist(name, files[0].file);
    await repo.addToPlaylist(name, files[1].file);
    await changed;

    expect((await repo.playlistSongs(name)).length, 2);
    await repo.moveInPlaylist(name, 0, 1);
    expect((await repo.playlistSongs(name)).first.file, files[1].file);
    await repo.removeFromPlaylist(name, 0);
    expect((await repo.playlistSongs(name)).single.file, files[0].file);

    await repo.renamePlaylist(name, '${name}_2');
    expect(
      (await repo.listPlaylists()).map((p) => p.playlist),
      contains('${name}_2'),
    );
    await repo.deletePlaylist('${name}_2');
    expect(await repo.playlistSongs('${name}_2'), isEmpty);
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('search handles quotes and apostrophes', () async {
    final all = await repo.allSongs();
    final titled = all.firstWhere(
      (s) => s.title?.first.contains("'") ?? false,
      orElse: () => all.first,
    );
    final title = titled.title!.first;
    final results = await repo.search(title);
    expect(results.map((s) => s.file), contains(titled.file));
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('fetches embedded cover art over a separate connection', () async {
    final all = await repo.allSongs();
    Uint8List? art;
    for (final s in all) {
      art = await repo.fetchCoverArt(s.file);
      if (art != null) break;
    }
    expect(art, isNotNull, reason: 'expected at least one song with art');
    // PNG or JPEG magic bytes.
    expect(art!.first, anyOf(0x89, 0xFF));
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);

  test('reconnects after the connection drops', () async {
    final proxy = _Proxy();
    await proxy.start(_host, _port!);
    final proxied = MpdRepository();
    await proxied.connect(host: '127.0.0.1', port: proxy.port);
    final statuses = <MpdConnectionStatus>[];
    proxied.connectionStatusStream.listen(statuses.add);

    // Wait for both the command and the idle connection.
    while (proxy.connections < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    proxy.dropAll();
    await _next(
      proxied.connectionStatusStream,
      (s) => s == MpdConnectionStatus.connected,
    ).timeout(const Duration(seconds: 15));
    expect(statuses, [
      MpdConnectionStatus.reconnecting,
      MpdConnectionStatus.connected,
    ]);

    // Still functional after reconnecting.
    expect((await proxied.allSongs()).length, greaterThanOrEqualTo(3));
    await proxied.dispose();
    await proxy.close();
  }, skip: _port == null ? 'MPD_TEST_PORT not set' : false);
}
