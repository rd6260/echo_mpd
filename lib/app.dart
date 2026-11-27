import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/screen/main_screen.dart';
import 'package:echo_mpd/screen/mpd_connection_gate_screen.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/widgets/message_listener.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Root widget: provides repositories and app-wide blocs.
class EchoApp extends StatefulWidget {
  const EchoApp({
    super.key,
    this.mpd,
    this.settings,
    this.albumArt,
    this.lyrics,
  });

  /// Optional overrides, mainly for tests.
  final MpdRepository? mpd;
  final SettingsRepository? settings;
  final AlbumArtRepository? albumArt;
  final LyricsService? lyrics;

  @override
  State<EchoApp> createState() => _EchoAppState();
}

class _EchoAppState extends State<EchoApp> {
  late final MpdRepository _mpd = widget.mpd ?? MpdRepository();
  late final SettingsRepository _settings =
      widget.settings ?? SettingsRepository();
  late final AlbumArtRepository _albumArt =
      widget.albumArt ?? AlbumArtRepository(mpd: _mpd);
  late final LyricsService _lyrics = widget.lyrics ?? LyricsService();
  late final AppLifecycleListener _lifecycle;

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    // Don't keep sockets open while the app isn't visible.
    _lifecycle = AppLifecycleListener(onHide: _mpd.pause, onShow: _mpd.resume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (widget.mpd == null) _mpd.dispose();
    if (widget.lyrics == null) _lyrics.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: _mpd),
        RepositoryProvider.value(value: _settings),
        RepositoryProvider.value(value: _albumArt),
        RepositoryProvider.value(value: _lyrics),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            lazy: false,
            create: (_) =>
                MpdConnectionBloc(mpd: _mpd, settings: _settings)
                  ..add(const ConnectionStarted()),
          ),
          BlocProvider(create: (_) => PlayerBloc(mpd: _mpd)),
          BlocProvider(
            create: (context) =>
                ProgressCubit(player: context.read<PlayerBloc>()),
          ),
          BlocProvider(create: (_) => QueueBloc(mpd: _mpd)),
          BlocProvider(create: (_) => FavoritesBloc(mpd: _mpd)),
          BlocProvider(create: (_) => LibraryBloc(mpd: _mpd)),
          BlocProvider(create: (_) => PlaylistsBloc(mpd: _mpd)),
          BlocProvider(create: (_) => TabCubit()),
        ],
        child: MaterialApp(
          title: 'Echo MPD',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          builder: (context, child) => MessageListener(
            messengerKey: _messengerKey,
            child: child ?? const SizedBox.shrink(),
          ),
          home: BlocConsumer<MpdConnectionBloc, MpdConnectionState>(
            listenWhen: (a, b) => a.isInApp && !b.isInApp,
            // Leaving the app (disconnect / server change): drop pushed routes.
            listener: (context, state) =>
                _navigatorKey.currentState?.popUntil((r) => r.isFirst),
            buildWhen: (a, b) => a.isInApp != b.isInApp,
            builder: (context, state) => state.isInApp
                ? const MainScreen()
                : const MpdConnectionGateScreen(),
          ),
        ),
      ),
    );
  }
}
