import 'package:echo_mpd/bloc/rule_playlist/rule_playlist_editor_cubit.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/screen/rule_playlist_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

class _MockArt extends Mock implements AlbumArtRepository {}

RulePreview _preview(int n) => RulePreview(
  trackCount: n,
  duration: Duration(minutes: 4 * n),
  tracks: [
    for (var i = 0; i < n && i < 3; i++)
      song('t$i.flac', title: 'Song $i', artist: 'Artist'),
  ],
);

void main() {
  setUpAll(() {
    registerFallbackValue(const PlaylistRules());
    registerFallbackValue(song('fallback.flac'));
  });

  late MockBackend backend;
  final asked = <PlaylistRules>[];

  setUp(() {
    asked.clear();
    backend = MockBackend(kind: BackendKind.echo);
    when(() => backend.previewRules(any())).thenAnswer((i) async {
      final rules = i.positionalArguments.first as PlaylistRules;
      asked.add(rules);
      if (rules.conditions.any((c) => c.value == '(')) {
        throw const BackendException(
          'condition 1: invalid regular expression: unclosed group',
        );
      }
      return _preview(rules.conditions.length * 10);
    });
  });

  RulePlaylistEditorCubit cubit({PlaylistInfo? playlist}) =>
      RulePlaylistEditorCubit(
        backend: backend,
        playlist: playlist,
        debounce: const Duration(milliseconds: 20),
      );

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('previews as the rules change, once typing stops', () async {
    final c = cubit();
    await settle();
    // A new playlist starts with one empty condition: nothing to ask yet.
    expect(c.state.incomplete, isTrue);
    expect(c.state.canSave, isFalse);
    expect(asked, isEmpty);

    var cond = c.state.rules.conditions.single;
    for (final v in ['r', 'ra', 'rad']) {
      cond = cond.copyWith(value: v);
      c.updateCondition(0, cond);
    }
    await settle();
    expect(asked.single.conditions.single.value, 'rad', reason: 'debounced');
    expect(c.state.preview!.trackCount, 10);

    c.setName('Radio');
    expect(c.state.canSave, isTrue);

    c.updateCondition(0, cond.copyWith(value: '('));
    await settle();
    expect(c.state.error, contains('invalid regular expression'));
    expect(c.state.canSave, isFalse);

    c.updateCondition(0, cond);
    await settle();
    expect(c.state.error, isNull);
    await c.close();
  });

  test(
    'saves a new playlist, or the rules and name of an existing one',
    () async {
      when(() => backend.createRulePlaylist(any(), any())).thenAnswer(
        (i) async => PlaylistInfo(
          name: i.positionalArguments.first as String,
          rules: i.positionalArguments[1] as PlaylistRules,
        ),
      );
      final c = cubit()
        ..setName('  Nineties  ')
        ..updateCondition(
          0,
          const RuleCondition(
            field: RuleField.date,
            op: RuleOp.matches,
            value: '^199',
          ),
        );
      await c.save();
      expect(c.state.saved?.name, 'Nineties');
      final rules =
          verify(
                () => backend.createRulePlaylist('Nineties', captureAny()),
              ).captured.single
              as PlaylistRules;
      expect(rules.conditions.single.value, '^199');
      await c.close();

      const existing = PlaylistInfo(
        name: 'Old',
        rules: PlaylistRules(
          conditions: [
            RuleCondition(
              field: RuleField.genre,
              op: RuleOp.matches,
              value: 'x',
            ),
          ],
        ),
      );
      when(
        () => backend.updateRulePlaylist(
          any(),
          rules: any(named: 'rules'),
          newName: any(named: 'newName'),
        ),
      ).thenAnswer((_) async => existing);
      final e = cubit(playlist: existing)..setMatchAll(false);
      await e.save();
      verify(
        () => backend.updateRulePlaylist(
          'Old',
          rules: existing.rules!.copyWith(matchAll: false),
          newName: null,
        ),
      ).called(1);
      await e.close();
    },
  );

  testWidgets('the editor lays out and can be filled in', (tester) async {
    final art = _MockArt();
    when(() => art.isResolved(any())).thenReturn(true);
    when(() => art.cached(any())).thenReturn(null);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<BackendRouter>.value(value: backend),
          RepositoryProvider<AlbumArtRepository>.value(value: art),
        ],
        child: const MaterialApp(home: RulePlaylistEditorScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New rule-based playlist'), findsOneWidget);
    expect(find.textContaining('Fill in every condition'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Mix');
    await tester.enterText(find.byType(TextField).at(1), 'radiohead');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('10 tracks · 40 min'), findsOneWidget);
    expect(find.text('Song 0'), findsOneWidget);

    // Another condition, then a yes/no field.
    await tester.tap(find.text('Add condition'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Genre').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Favorite'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Favorite').last);
    await tester.pumpAndSettle();
    expect(find.text('Yes'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('20 tracks · 1 h 20 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
