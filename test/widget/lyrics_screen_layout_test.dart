import 'dart:io';

import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/screen/lyrics_screen.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

class _Lyrics extends Mock implements LyricsService {}

class _Settings extends Mock implements SettingsRepository {}

class _Art extends Mock implements AlbumArtRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(LyricsSource.lrclib);
    registerFallbackValue(song('fallback.flac'));
  });

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final current = song(
      'a.flac',
      title: 'Title',
      artist: 'Artist',
      album: 'Album',
      seconds: 200,
    );
    final backend = MockBackend(song: current);
    final service = _Lyrics();
    final settings = _Settings();
    final art = _Art();
    when(
      () => settings.loadLyricsSource(),
    ).thenAnswer((_) async => LyricsSource.lrclib);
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
        lines: [
          for (var i = 0; i < 40; i++)
            LyricsLine(text: 'line $i', startTimeMs: i * 4000),
        ],
        isInstrumental: false,
        artist: 'Artist',
        title: 'Title',
      ),
    );
    when(() => art.isResolved(any())).thenReturn(true);
    when(() => art.cached(any())).thenReturn(null as File?);

    final player = PlayerBloc(backend: backend);
    final progress = ProgressCubit(player: player);
    addTearDown(() async {
      await progress.close();
      await player.close();
    });
    backend.songs.add(current);

    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<MusicBackend>.value(value: backend),
          RepositoryProvider<LyricsService>.value(value: service),
          RepositoryProvider<SettingsRepository>.value(value: settings),
          RepositoryProvider<AlbumArtRepository>.value(value: art),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: player),
            BlocProvider.value(value: progress),
          ],
          child: const MaterialApp(home: LyricsScreen()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final (name, size, landscape) in [
    ('phone landscape', const Size(800, 360), true),
    ('small phone landscape', const Size(640, 320), true),
    ('tablet landscape', const Size(1280, 800), true),
    ('phone portrait', const Size(390, 844), false),
  ]) {
    testWidgets('lays out without overflow: $name', (tester) async {
      await pumpAt(tester, size);
      expect(tester.takeException(), isNull);
      expect(find.text('line 0'), findsOneWidget);
      final title = tester.getCenter(find.text('Title'));
      final lyric = tester.getTopLeft(find.text('line 0'));
      if (landscape) {
        // The song beside the lyrics, not above them.
        expect(title.dx, lessThan(lyric.dx));
        expect(find.text('Artist · Album'), findsOneWidget);
      } else {
        expect(title.dy, lessThan(lyric.dy));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
