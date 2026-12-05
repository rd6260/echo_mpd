import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(false);
    registerFallbackValue(Duration.zero);
  });

  late MockBackend mpd;
  final now = DateTime(2026, 1, 1, 12);

  setUp(() {
    mpd = MockBackend();
    when(() => mpd.setRepeat(any())).thenAnswer((_) async {});
    when(() => mpd.setSingle(any())).thenAnswer((_) async {});
    when(() => mpd.setRandom(any())).thenAnswer((_) async {});
    when(() => mpd.seek(any())).thenAnswer((_) async {});
    when(() => mpd.togglePlayPause()).thenAnswer((_) async {});
  });

  PlayerBloc build() => PlayerBloc(backend: mpd, clock: () => now);

  test('maps MPD status into state', () async {
    final bloc = build();
    mpd.statuses.add(
      const PlaybackStatus(
        state: PlayState.play,
        elapsed: Duration(milliseconds: 12500),
        duration: Duration(seconds: 200),
        repeat: true,
        single: true,
        random: true,
        volume: 42,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final s = bloc.state;
    expect(s.isPlaying, isTrue);
    expect(s.elapsed, const Duration(milliseconds: 12500));
    expect(s.totalDuration, const Duration(seconds: 200));
    expect(s.repeatMode, PlaybackRepeat.one);
    expect(s.random, isTrue);
    expect(s.volume, 42);
    await bloc.close();
  });

  test('no volume control maps to null', () async {
    final bloc = build();
    mpd.statuses.add(const PlaybackStatus());
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.volume, isNull);
    await bloc.close();
  });

  /// Builds the bloc and lets the initial seeding settle, then records states.
  Future<(PlayerBloc, List<PlayerState>)> settled() async {
    final bloc = build();
    await Future<void>.delayed(Duration.zero);
    final states = <PlayerState>[];
    bloc.stream.listen(states.add);
    return (bloc, states);
  }

  test('repeat cycles off → all → one → off', () async {
    final (bloc, states) = await settled();
    for (var i = 0; i < 3; i++) {
      bloc.add(const RepeatModeCycled());
      await Future<void>.delayed(Duration.zero);
    }
    expect(states.map((s) => s.repeatMode), [
      PlaybackRepeat.all,
      PlaybackRepeat.one,
      PlaybackRepeat.off,
    ]);
    verify(() => mpd.setRepeat(true)).called(1);
    verify(() => mpd.setSingle(true)).called(1);
    verify(() => mpd.setRepeat(false)).called(1);
    await bloc.close();
  });

  test('command errors surface as a UI message', () async {
    when(() => mpd.togglePlayPause()).thenThrow(const BackendException('boom'));
    final (bloc, states) = await settled();
    bloc.add(const PlayPauseToggled());
    await Future<void>.delayed(Duration.zero);
    expect(states.single.message?.text, 'boom');
    expect(states.single.message?.isError, isTrue);
    await bloc.close();
  });

  test('seek updates elapsed optimistically and clamps negatives', () async {
    final bloc = build();
    bloc.add(const SeekRequested(Duration(seconds: -3)));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.elapsed, Duration.zero);
    verify(() => mpd.seek(Duration.zero)).called(1);
    await bloc.close();
  });

  test('positionAt extrapolates while playing and clamps to duration', () {
    final state = PlayerState(
      playback: PlayState.play,
      elapsed: const Duration(seconds: 10),
      elapsedAt: now,
      duration: const Duration(seconds: 12),
    );
    expect(
      state.positionAt(now.add(const Duration(seconds: 1))),
      const Duration(seconds: 11),
    );
    expect(
      state.positionAt(now.add(const Duration(seconds: 5))),
      const Duration(seconds: 12),
    );
    expect(
      state
          .copyWith(playback: PlayState.pause)
          .positionAt(now.add(const Duration(seconds: 5))),
      const Duration(seconds: 10),
    );
  });

  test('ProgressCubit ticks only while playing', () {
    fakeAsync((async) {
      var clock = now;
      final bloc = PlayerBloc(backend: mpd, clock: () => clock);
      final cubit = ProgressCubit(player: bloc, clock: () => clock);
      final emitted = <Duration>[];
      cubit.stream.listen(emitted.add);

      mpd.statuses.add(
        const PlaybackStatus(state: PlayState.play, elapsed: Duration.zero),
      );
      async.flushMicrotasks();
      clock = now.add(const Duration(milliseconds: 600));
      async.elapse(const Duration(milliseconds: 600));
      expect(emitted.last, const Duration(milliseconds: 600));

      final count = emitted.length;
      mpd.statuses.add(
        const PlaybackStatus(
          state: PlayState.pause,
          elapsed: Duration(milliseconds: 600),
        ),
      );
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      // Only the sync emission after pausing, no further ticks.
      expect(emitted.length, lessThanOrEqualTo(count + 1));

      cubit.close();
      bloc.close();
      async.flushMicrotasks();
    });
  });
}
