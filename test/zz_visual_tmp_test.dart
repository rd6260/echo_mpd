import 'dart:io';
import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/download_progress_bar.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _C extends Mock implements DownloadsCubit {}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('shot', (t) async {
    await _font('Roboto', ['/home/senku/.flutter/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf', '/home/senku/.flutter/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf']);
    await _font('MaterialIcons', ['/home/senku/.flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    t.view.physicalSize = const Size(1080, 900);
    t.view.devicePixelRatio = 2.625;
    const s = DownloadsState(
      queued: [],
      active: Track(file: 'x', title: 'Everything In Its Right Place'),
      batchTotal: 12, batchDone: 4, progress: 0.5,
    );
    final c = _C();
    when(() => c.state).thenReturn(s);
    when(() => c.stream).thenAnswer((_) => const Stream.empty());
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(top: 24), size: Size(411, 343)),
        child: BlocProvider<DownloadsCubit>.value(
          value: c,
          child: const Stack(children: [
            TabPage(title: 'Home', subtitle: '1,077 songs', slivers: [], actions: [PillButton(icon: Icons.shuffle, label: 'Shuffle', onTap: null)]),
            Align(alignment: Alignment.topCenter, child: DownloadProgressBar()),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await expectLater(find.byType(Stack).first, matchesGoldenFile('/tmp/claude-1000/s/380176123491/scratchpad/pill.png'));
  });
}
