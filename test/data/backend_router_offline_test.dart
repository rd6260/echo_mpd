import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/echo_backend.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/mpd_backend.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/local/local_player.dart';
import 'package:echo_mpd/data/local/local_store.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockMpd extends Mock implements MpdBackend {}

class _MockEcho extends Mock implements EchoBackend {}

class _MockLocal extends Mock implements LocalPlayer {}

const _grace = Duration(milliseconds: 60);

Future<void> _wait([Duration d = Duration.zero]) =>
    Future<void>.delayed(d + const Duration(milliseconds: 20));

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late StreamController<BackendConnectionStatus> echoStatus;
  late _MockEcho echo;
  late _MockLocal local;
  late BackendRouter router;
  late List<BackendConnectionStatus> seen;
  var status = BackendConnectionStatus.disconnected;
  var phonePlaying = false;

  void set(BackendConnectionStatus s) {
    status = s;
    echoStatus.add(s);
  }

  setUp(() async {
    echoStatus = StreamController.broadcast();
    echo = _MockEcho();
    local = _MockLocal();
    final mpd = _MockMpd();
    phonePlaying = false;
    for (final b in <MusicBackend>[mpd, echo]) {
      when(() => b.changes).thenAnswer((_) => const Stream.empty());
      when(() => b.currentSongStream).thenAnswer((_) => const Stream.empty());
      when(() => b.statusStream).thenAnswer((_) => const Stream.empty());
      when(() => b.queueStream).thenAnswer((_) => const Stream.empty());
      when(() => b.status).thenReturn(const PlaybackStatus());
      when(() => b.queue).thenReturn(const []);
      when(() => b.currentSong).thenReturn(null);
      when(() => b.disconnect()).thenAnswer((_) async {});
    }
    when(
      () => mpd.connectionStatusStream,
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => echo.connectionStatusStream,
    ).thenAnswer((_) => echoStatus.stream);
    when(() => echo.connectionStatus).thenAnswer((_) => status);
    when(
      () => echo.isConnected,
    ).thenAnswer((_) => status == BackendConnectionStatus.connected);
    when(() => echo.kind).thenReturn(BackendKind.echo);
    when(() => echo.capabilities).thenReturn(
      const BackendCapabilities(streaming: true, serverLyrics: true),
    );
    when(() => echo.submitScrobbles(any())).thenAnswer((_) async => true);
    when(
      () => echo.connect(
        host: any(named: 'host'),
        port: any(named: 'port'),
        token: any(named: 'token'),
        store: any(named: 'store'),
      ),
    ).thenAnswer((_) async => set(BackendConnectionStatus.connected));

    when(() => local.currentSongStream).thenAnswer((_) => const Stream.empty());
    when(() => local.statusStream).thenAnswer((_) => const Stream.empty());
    when(() => local.queueStream).thenAnswer((_) => const Stream.empty());
    when(() => local.currentSong).thenReturn(null);
    when(() => local.queue).thenReturn(const []);
    when(() => local.status).thenAnswer(
      (_) => PlaybackStatus(
        state: phonePlaying ? PlayState.play : PlayState.pause,
      ),
    );
    when(() => local.clearQueue()).thenAnswer((_) async {});

    router = BackendRouter(
      mpd: mpd,
      echo: echo,
      local: local,
      offlineAfter: _grace,
    );
    seen = [];
    router.connectionStatusStream.listen(seen.add);
    await router.connect(
      ServerConfig(
        kind: BackendKind.echo,
        host: 'offline-test-${DateTime.now().microsecondsSinceEpoch}',
        port: 6681,
      ),
    );
    await _wait();
    seen.clear();
  });

  setUpAll(() {
    registerFallbackValue(_FakeStore());
    registerFallbackValue(<Track>[]);
  });

  tearDown(() async {
    await router.disconnect();
    await echoStatus.close();
  });

  test('a short drop goes unnoticed', () async {
    set(BackendConnectionStatus.reconnecting);
    await _wait();
    expect(router.isOffline, isFalse);
    set(BackendConnectionStatus.connected);
    await _wait(_grace);
    expect(seen, [BackendConnectionStatus.connected]);
    expect(router.localMode, isFalse);
  });

  test('a server that stays away is offline; playback moves to the phone '
      'and back', () async {
    set(BackendConnectionStatus.reconnecting);
    await _wait(_grace);
    expect(router.isOffline, isTrue);
    expect(router.connectionStatus, BackendConnectionStatus.offline);
    expect(seen, [BackendConnectionStatus.offline]);
    expect(router.localMode, isTrue);

    set(BackendConnectionStatus.connected);
    await _wait();
    expect(router.isOffline, isFalse);
    expect(router.localMode, isFalse, reason: 'it was not the user\'s choice');
  });

  test('the phone keeps playing when the server comes back', () async {
    set(BackendConnectionStatus.reconnecting);
    await _wait(_grace);
    phonePlaying = true;
    set(BackendConnectionStatus.connected);
    await _wait();
    expect(router.localMode, isTrue);
  });

  test('a phone chosen by the user stays chosen', () async {
    await router.setLocalMode(true);
    set(BackendConnectionStatus.reconnecting);
    await _wait(_grace);
    set(BackendConnectionStatus.connected);
    await _wait();
    expect(router.localMode, isTrue);
  });

  test('the phone and the server keep separate queues', () async {
    const serverSong = Track(file: 'server.mp3', id: 1);
    const phoneSong = Track(file: 'phone.mp3', id: 1);
    when(() => echo.queue).thenReturn(const [serverSong]);
    when(() => local.queue).thenReturn(const [phoneSong]);
    when(() => local.addAllToQueue(any())).thenAnswer((_) async {});
    when(() => echo.addAllToQueue(any())).thenAnswer((_) async {});

    expect(router.queue, [serverSong]);
    await router.setLocalMode(true);
    expect(router.queue, [phoneSong]);
    await router.addAllToQueue(const [Track(file: 'new.mp3')]);
    verify(() => local.addAllToQueue(any())).called(1);

    await router.setLocalMode(false);
    expect(router.queue, [serverSong]);
    await router.addAllToQueue(const [Track(file: 'new.mp3')]);
    verify(() => echo.addAllToQueue(any())).called(1);

    // Switching hands nothing over and stops nothing, either way.
    verifyNever(
      () => echo.replaceQueue(
        any(),
        startIndex: any(named: 'startIndex'),
        shuffle: any(named: 'shuffle'),
      ),
    );
    verifyNever(
      () => local.replaceQueue(
        any(),
        startIndex: any(named: 'startIndex'),
        shuffle: any(named: 'shuffle'),
      ),
    );
    verifyNever(() => echo.togglePlayPause());
    verifyNever(() => local.togglePlayPause());
    verifyNever(() => local.addAllToQueue(const [serverSong]));
  });
}

class _FakeStore extends Fake implements LocalStore {}
