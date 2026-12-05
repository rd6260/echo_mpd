import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

class MockLyricsService extends Mock implements LyricsService {}

class MockSettingsRepository extends Mock implements SettingsRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(LyricsSource.lrclib);
    registerFallbackValue(song('fallback.flac'));
  });

  test('fetches with the configured source and the song duration', () async {
    final current = song(
      'a.flac',
      title: 'Title',
      artist: 'Artist',
      album: 'Album',
      seconds: 245,
    );
    final mpd = MockBackend(song: current);
    final service = MockLyricsService();
    final settings = MockSettingsRepository();
    when(
      () => settings.loadLyricsSource(),
    ).thenAnswer((_) async => LyricsSource.musixmatch);
    when(
      () => service.fetchLyrics(
        artist: any(named: 'artist'),
        title: any(named: 'title'),
        album: any(named: 'album'),
        duration: any(named: 'duration'),
        source: any(named: 'source'),
        forceRefresh: any(named: 'forceRefresh'),
      ),
    ).thenAnswer(
      (_) async => const LyricsResult(
        lines: [
          LyricsLine(text: 'one', startTimeMs: 1000),
          LyricsLine(text: 'two', startTimeMs: 2000),
        ],
        isInstrumental: false,
        artist: 'Artist',
        title: 'Title',
      ),
    );

    final bloc = LyricsBloc(backend: mpd, service: service, settings: settings);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.status, LyricsStatus.loaded);
    expect(bloc.state.synced, isTrue);
    verify(
      () => service.fetchLyrics(
        artist: 'Artist',
        title: 'Title',
        album: 'Album',
        duration: const Duration(seconds: 245),
        source: LyricsSource.musixmatch,
        forceRefresh: false,
      ),
    ).called(1);
    await bloc.close();
  });

  group('with an Echo server', () {
    final current = song('a.flac', title: 'Title', artist: 'Artist');
    late MockBackend echo;
    late MockLyricsService service;
    late MockSettingsRepository settings;

    void phoneFinds(String text) =>
        when(
          () => service.fetchLyrics(
            artist: any(named: 'artist'),
            title: any(named: 'title'),
            album: any(named: 'album'),
            duration: any(named: 'duration'),
            source: any(named: 'source'),
            forceRefresh: any(named: 'forceRefresh'),
          ),
        ).thenAnswer(
          (_) async => LyricsResult(
            lines: [LyricsLine(text: text, startTimeMs: 0)],
            isInstrumental: false,
            artist: 'Artist',
            title: 'Title',
          ),
        );

    setUp(() {
      echo = MockBackend(song: current, kind: BackendKind.echo);
      service = MockLyricsService();
      settings = MockSettingsRepository();
      // The phone's own setting doesn't apply to Echo.
      when(
        () => settings.loadLyricsSource(),
      ).thenAnswer((_) async => LyricsSource.musixmatch);
    });

    test('uses the lyrics from the server', () async {
      when(() => echo.lyrics(any())).thenAnswer(
        (_) async => const ServerLyrics(
          source: 'embedded',
          synced: true,
          lines: [(1000, 'one'), (2000, 'two')],
        ),
      );
      final bloc = LyricsBloc(
        backend: echo,
        service: service,
        settings: settings,
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LyricsStatus.loaded);
      expect(bloc.state.synced, isTrue);
      expect(bloc.state.lines.map((l) => l.text), ['one', 'two']);
      expect(bloc.state.credit, 'Lyrics from the music file');
      verifyNever(
        () => service.fetchLyrics(
          artist: any(named: 'artist'),
          title: any(named: 'title'),
          album: any(named: 'album'),
          duration: any(named: 'duration'),
          source: any(named: 'source'),
          forceRefresh: any(named: 'forceRefresh'),
        ),
      );
      await bloc.close();
    });

    test('falls back to LRCLIB, and reloading asks the server again', () async {
      var calls = 0;
      when(() => echo.lyrics(any())).thenAnswer((_) async {
        calls++;
        throw const BackendException('Cannot reach the server');
      });
      phoneFinds('from lrclib');
      final bloc = LyricsBloc(
        backend: echo,
        service: service,
        settings: settings,
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LyricsStatus.loaded);
      expect(bloc.state.lines.single.text, 'from lrclib');
      expect(bloc.state.credit, 'Lyrics provided by LRCLIB');
      expect(bloc.state.viaServer, isTrue);
      verify(
        () => service.fetchLyrics(
          artist: 'Artist',
          title: 'Title',
          album: any(named: 'album'),
          duration: any(named: 'duration'),
          source: LyricsSource.lrclib,
          forceRefresh: false,
        ),
      ).called(1);

      // Reload, as the lyrics screen does it.
      bloc.add(
        LyricsRequested(
          current,
          force: true,
          source: bloc.state.chosen ? bloc.state.source : null,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);

      // A provider picked by hand skips the server.
      bloc.add(LyricsRequested(current, source: LyricsSource.musixmatch));
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      expect(bloc.state.chosen, isTrue);
      await bloc.close();
    });

    test('the server having nothing falls back too', () async {
      when(() => echo.lyrics(any())).thenAnswer(
        (_) async =>
            const ServerLyrics(source: 'none', synced: false, lines: []),
      );
      phoneFinds('found');
      final bloc = LyricsBloc(
        backend: echo,
        service: service,
        settings: settings,
      );
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.lines.single.text, 'found');
      await bloc.close();
    });
  });
}
