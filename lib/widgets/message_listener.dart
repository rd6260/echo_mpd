import 'package:echo_mpd/bloc/downloads/downloads_cubit.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/playback_target/playback_target_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shows [UiMessage]s emitted by the app-wide blocs as snackbars.
class MessageListener extends StatelessWidget {
  const MessageListener({
    super.key,
    required this.messengerKey,
    required this.child,
  });

  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  void _show(UiMessage? message) {
    if (message == null) return;
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message.text),
          backgroundColor: message.isError
              ? AppColors.primary
              : AppColors.surfaceHigh,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<PlayerBloc, PlayerState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
        BlocListener<QueueBloc, QueueState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
        BlocListener<FavoritesBloc, FavoritesState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
        BlocListener<PlaylistsBloc, PlaylistsState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
        BlocListener<DownloadsCubit, DownloadsState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
        BlocListener<PlaybackTargetCubit, PlaybackTargetState>(
          listenWhen: (a, b) => b.message != null && a.message != b.message,
          listener: (_, s) => _show(s.message),
        ),
      ],
      child: child,
    );
  }
}
