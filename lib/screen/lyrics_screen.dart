import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/widgets/lyrics_view.dart';
import 'package:echo_mpd/widgets/player_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key});

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => LyricsBloc(
        mpd: context.read<MpdRepository>(),
        service: context.read<LyricsService>(),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: BlocSelector<PlayerBloc, PlayerState, String>(
            selector: (s) => s.song == null
                ? ''
                : '${s.song!.displayTitle} · ${s.song!.displayArtist}',
            builder: (context, title) => Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, color: Colors.white70),
            ),
          ),
        ),
        body: const Column(
          children: [
            Expanded(child: LyricsView()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: PlayerProgress(),
            ),
            ControlButtonsWidget(showModes: false),
            SizedBox(height: 50),
          ],
        ),
      ),
    );
  }
}
