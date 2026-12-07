import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PlaybackTargetState extends Equatable {
  const PlaybackTargetState({
    this.local = false,
    this.busy = false,
    this.canPlayLocally = false,
    this.offline = false,
    this.kind = BackendKind.mpd,
    this.host,
    this.message,
    this.canContinue = false,
  });

  /// Music plays on this phone (true) or on the server (false).
  final bool local;
  final bool busy;
  final bool canPlayLocally;

  /// The server is unreachable; only the phone can play.
  final bool offline;
  final BackendKind kind;

  /// Server address, e.g. `192.168.1.10:6681`.
  final String? host;
  final UiMessage? message;

  /// Playback can move to the other player (an Echo server that is online).
  final bool canContinue;

  PlaybackTargetState copyWith({
    bool? local,
    bool? busy,
    bool? canPlayLocally,
    bool? offline,
    BackendKind? kind,
    String? host,
    UiMessage? message,
    bool? canContinue,
  }) => PlaybackTargetState(
    local: local ?? this.local,
    busy: busy ?? this.busy,
    canPlayLocally: canPlayLocally ?? this.canPlayLocally,
    offline: offline ?? this.offline,
    kind: kind ?? this.kind,
    host: host ?? this.host,
    message: message,
    canContinue: canContinue ?? this.canContinue,
  );

  @override
  List<Object?> get props => [
    local,
    busy,
    canPlayLocally,
    offline,
    kind,
    host,
    message,
    canContinue,
  ];
}

/// The "play on this phone / control the server" switch.
class PlaybackTargetCubit extends Cubit<PlaybackTargetState> {
  PlaybackTargetCubit({
    required BackendRouter router,
    required SettingsRepository settings,
  }) : _router = router,
       _settings = settings,
       super(const PlaybackTargetState()) {
    _subs.addAll([
      router.localModeStream.listen((_) => _refresh()),
      router.connectionStatusStream.listen((_) => _refresh()),
      router.storeChanges.listen((_) => _refresh()),
    ]);
    _refresh();
  }

  final BackendRouter _router;
  final SettingsRepository _settings;
  final _subs = <StreamSubscription<dynamic>>[];

  void _refresh() {
    if (isClosed) return;
    emit(
      state.copyWith(
        local: _router.localMode,
        canPlayLocally: _router.canPlayLocally,
        offline: _router.isOffline,
        kind: _router.kind,
        host: _router.host == null ? null : '${_router.host}:${_router.port}',
        canContinue: _router.canContinueElsewhere,
      ),
    );
  }

  Future<void> setLocal(bool local) async {
    if (local == state.local || state.busy) return;
    if (!local && state.offline) {
      emit(
        state.copyWith(
          message: UiMessage(
            'The server is offline; playing on this phone',
            isError: true,
          ),
        ),
      );
      return;
    }
    emit(state.copyWith(busy: true));
    try {
      await _router.setLocalMode(local);
      await _settings.saveLocalMode(local);
      emit(
        state.copyWith(
          busy: false,
          local: _router.localMode,
          message: UiMessage(
            local ? 'Playing on this phone' : 'Controlling the server',
          ),
        ),
      );
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          busy: false,
          local: _router.localMode,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  /// Moves the queue and what's playing to the other player and switches to it.
  Future<void> continueElsewhere() async {
    if (state.busy) return;
    final toPhone = !state.local;
    emit(state.copyWith(busy: true));
    try {
      await _router.continueElsewhere();
      await _settings.saveLocalMode(_router.localMode);
      emit(
        state.copyWith(
          busy: false,
          local: _router.localMode,
          message: UiMessage(
            toPhone ? 'Continuing on this phone' : 'Continuing on the server',
          ),
        ),
      );
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          busy: false,
          local: _router.localMode,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  @override
  Future<void> close() {
    for (final s in _subs) {
      s.cancel();
    }
    return super.close();
  }
}
