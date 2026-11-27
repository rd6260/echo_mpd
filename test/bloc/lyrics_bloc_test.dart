import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_mpd_repository.dart';

class MockLyricsService extends Mock implements LyricsService {}

class MockSettingsRepository extends Mock implements SettingsRepository {}

void main() {
  setUpAll(() => registerFallbackValue(LyricsSource.lrclib));

  test('fetches with the configured source and the song duration', () async {
    final current = song(
      'a.flac',
      title: 'Title',
      artist: 'Artist',
      album: 'Album',
      seconds: 245,
    );
    final mpd = MockMpdRepository(song: current);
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

    final bloc = LyricsBloc(mpd: mpd, service: service, settings: settings);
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
}
