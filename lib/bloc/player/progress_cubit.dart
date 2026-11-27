import 'dart:async';

import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Emits the current playback position a few times per second.
///
/// MPD only reports elapsed time when its status changes, so the position is
/// extrapolated locally from the last [PlayerState]. Keeping this out of
/// [PlayerBloc] means only progress widgets rebuild on every tick.
class ProgressCubit extends Cubit<Duration> {
  ProgressCubit({
    required PlayerBloc player,
    this.tick = const Duration(milliseconds: 200),
    DateTime Function()? clock,
  }) : _player = player,
       _clock = clock ?? DateTime.now,
       super(player.state.positionAt((clock ?? DateTime.now)())) {
    _sub = player.stream.listen(_sync);
    _sync(player.state);
  }

  final PlayerBloc _player;
  final Duration tick;
  final DateTime Function() _clock;
  late final StreamSubscription<PlayerState> _sub;
  Timer? _timer;

  void _sync(PlayerState state) {
    _emitPosition();
    if (state.isPlaying) {
      _timer ??= Timer.periodic(tick, (_) => _emitPosition());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _emitPosition() {
    if (!isClosed) emit(_player.state.positionAt(_clock()));
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    _sub.cancel();
    return super.close();
  }
}
