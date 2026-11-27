import 'package:echo_mpd/app.dart';
import 'package:flutter/widgets.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_mpd_repository.dart';

void main() {
  testWidgets('shows the connection dialog when no server is saved', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final mpd = MockMpdRepository(connected: false);
    when(() => mpd.pause()).thenReturn(null);
    when(() => mpd.resume()).thenReturn(null);

    await tester.pumpWidget(EchoApp(mpd: mpd, settings: SettingsRepository()));
    await tester.pump(); // load settings
    await tester.pump(const Duration(milliseconds: 400)); // dialog delay
    await tester.pump(const Duration(milliseconds: 400)); // dialog animation

    expect(find.text('Connect'), findsWidgets);
  });

  testWidgets('enters the main screen after connecting', (tester) async {
    SharedPreferences.setMockInitialValues({'mpd_ip': 'box', 'mpd_port': 6600});
    final mpd = MockMpdRepository();
    when(() => mpd.connect(host: 'box', port: 6600)).thenAnswer((_) async {});
    when(() => mpd.allSongs()).thenAnswer((_) async => []);
    when(() => mpd.playlistSongs(any())).thenAnswer((_) async => []);
    when(() => mpd.listPlaylists()).thenAnswer((_) async => []);
    when(() => mpd.pause()).thenReturn(null);
    when(() => mpd.resume()).thenReturn(null);

    await tester.pumpWidget(EchoApp(mpd: mpd, settings: SettingsRepository()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('QUEUE'), findsOneWidget);
    verify(() => mpd.connect(host: 'box', port: 6600)).called(1);

    // Unmount to dispose timers/streams.
    await tester.pumpWidget(const SizedBox());
  });
}
