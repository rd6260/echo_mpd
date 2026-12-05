import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class RulePlaylistEditorState extends Equatable {
  const RulePlaylistEditorState({
    this.originalName,
    this.name = '',
    this.rules = const PlaylistRules(),
    this.preview,
    this.previewing = false,
    this.error,
    this.saving = false,
    this.saved,
    this.message,
  });

  /// The playlist being edited; null for a new one.
  final String? originalName;
  final String name;
  final PlaylistRules rules;

  /// What the current rules select (null before the first answer).
  final RulePreview? preview;
  final bool previewing;

  /// Why the server refused the rules, e.g. an invalid regular expression.
  final String? error;
  final bool saving;

  /// Set once saved: the screen closes.
  final PlaylistInfo? saved;
  final UiMessage? message;

  bool get isNew => originalName == null;

  /// Conditions still waiting for a value.
  bool get incomplete => rules.conditions.any(
    (c) => c.field.kind != RuleKind.bool && c.value.trim().isEmpty,
  );

  bool get canSave =>
      name.trim().isNotEmpty && !incomplete && error == null && !saving;

  RulePlaylistEditorState copyWith({
    String? name,
    PlaylistRules? rules,
    RulePreview? Function()? preview,
    bool? previewing,
    String? Function()? error,
    bool? saving,
    PlaylistInfo? saved,
    UiMessage? message,
  }) => RulePlaylistEditorState(
    originalName: originalName,
    name: name ?? this.name,
    rules: rules ?? this.rules,
    preview: preview != null ? preview() : this.preview,
    previewing: previewing ?? this.previewing,
    error: error != null ? error() : this.error,
    saving: saving ?? this.saving,
    saved: saved ?? this.saved,
    message: message,
  );

  @override
  List<Object?> get props => [
    originalName,
    name,
    rules,
    preview?.trackCount,
    preview?.tracks,
    previewing,
    error,
    saving,
    saved,
    message,
  ];
}

/// Edits the rules of a new or existing rule-based playlist, showing what they
/// match as they change.
class RulePlaylistEditorCubit extends Cubit<RulePlaylistEditorState> {
  RulePlaylistEditorCubit({
    required BackendRouter backend,
    PlaylistInfo? playlist,
    this.debounce = const Duration(milliseconds: 400),
  }) : _backend = backend,
       super(
         RulePlaylistEditorState(
           originalName: playlist?.name,
           name: playlist?.name ?? '',
           rules:
               playlist?.rules ??
               const PlaylistRules(
                 conditions: [
                   RuleCondition(field: RuleField.artist, op: RuleOp.matches),
                 ],
               ),
         ),
       ) {
    _schedulePreview(immediately: true);
  }

  final BackendRouter _backend;
  final Duration debounce;
  Timer? _timer;

  /// Only the answer to the latest request counts.
  int _request = 0;

  void setName(String name) => emit(state.copyWith(name: name));

  void setMatchAll(bool all) => _setRules(state.rules.copyWith(matchAll: all));

  void addCondition() => _setRules(
    state.rules.copyWith(
      conditions: [
        ...state.rules.conditions,
        const RuleCondition(field: RuleField.genre, op: RuleOp.matches),
      ],
    ),
  );

  void updateCondition(int index, RuleCondition condition) {
    final list = [...state.rules.conditions];
    list[index] = condition;
    _setRules(state.rules.copyWith(conditions: list));
  }

  void removeCondition(int index) {
    final list = [...state.rules.conditions]..removeAt(index);
    _setRules(state.rules.copyWith(conditions: list));
  }

  /// Null: album order.
  void setSort(RuleField? field) => _setRules(
    state.rules.copyWith(
      sort: () => field,
      // Newest / most played first is what people usually want.
      descending: field != null && field.kind != RuleKind.text,
    ),
  );

  void setDescending(bool desc) =>
      _setRules(state.rules.copyWith(descending: desc));

  void setLimit(int? limit) => _setRules(
    state.rules.copyWith(limit: () => (limit ?? 0) > 0 ? limit : null),
  );

  void _setRules(PlaylistRules rules) {
    emit(state.copyWith(rules: rules));
    _schedulePreview();
  }

  void _schedulePreview({bool immediately = false}) {
    _timer?.cancel();
    final id = ++_request;
    if (state.incomplete) {
      emit(state.copyWith(previewing: false, error: () => null));
      return;
    }
    emit(state.copyWith(previewing: true));
    _timer = Timer(immediately ? Duration.zero : debounce, () => _preview(id));
  }

  Future<void> _preview(int id) async {
    final rules = state.rules;
    try {
      final preview = await _backend.previewRules(rules);
      if (isClosed || id != _request) return;
      emit(
        state.copyWith(
          preview: () => preview,
          previewing: false,
          error: () => null,
        ),
      );
    } on BackendException catch (e) {
      if (isClosed || id != _request) return;
      emit(state.copyWith(previewing: false, error: () => e.message));
    }
  }

  Future<void> save() async {
    if (!state.canSave) return;
    emit(state.copyWith(saving: true));
    final name = state.name.trim();
    try {
      final saved = state.isNew
          ? await _backend.createRulePlaylist(name, state.rules)
          : await _backend.updateRulePlaylist(
              state.originalName!,
              rules: state.rules,
              newName: name == state.originalName ? null : name,
            );
      emit(state.copyWith(saving: false, saved: saved));
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          saving: false,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
