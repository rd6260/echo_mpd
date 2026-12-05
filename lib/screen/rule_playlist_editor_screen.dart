import 'package:echo_mpd/bloc/rule_playlist/rule_playlist_editor_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Creates a rule-based playlist, or edits the rules of [playlist]. Pops with
/// the saved [PlaylistInfo].
class RulePlaylistEditorScreen extends StatelessWidget {
  const RulePlaylistEditorScreen({super.key, this.playlist});

  final PlaylistInfo? playlist;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => RulePlaylistEditorCubit(
        backend: context.read<BackendRouter>(),
        playlist: playlist,
      ),
      child: const _EditorView(),
    );
  }
}

class _EditorView extends StatefulWidget {
  const _EditorView();

  @override
  State<_EditorView> createState() => _EditorViewState();
}

class _EditorViewState extends State<_EditorView> {
  late final TextEditingController _name;

  /// Stable keys for the condition cards, so their text fields keep their
  /// state when another card is removed.
  final List<int> _keys = [];
  int _nextKey = 0;

  @override
  void initState() {
    super.initState();
    final state = context.read<RulePlaylistEditorCubit>().state;
    _name = TextEditingController(text: state.name);
    for (var i = 0; i < state.rules.conditions.length; i++) {
      _keys.add(_nextKey++);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add(RulePlaylistEditorCubit cubit) {
    setState(() => _keys.add(_nextKey++));
    cubit.addCondition();
  }

  void _remove(RulePlaylistEditorCubit cubit, int index) {
    setState(() => _keys.removeAt(index));
    cubit.removeCondition(index);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<RulePlaylistEditorCubit>();
    return BlocConsumer<RulePlaylistEditorCubit, RulePlaylistEditorState>(
      listenWhen: (a, b) =>
          (b.message != null && a.message != b.message) ||
          (b.saved != null && a.saved == null),
      listener: (context, state) {
        if (state.saved != null) {
          Navigator.of(context).pop(state.saved);
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.message!.text),
            backgroundColor: state.message!.isError
                ? Colors.red.shade800
                : AppColors.primary,
          ),
        );
      },
      builder: (context, state) {
        final conditions = state.rules.conditions;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            title: Text(
              state.isNew ? 'New rule-based playlist' : 'Edit rules',
              style: const TextStyle(fontSize: 18),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: state.saving
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : TextButton(
                        onPressed: state.canSave ? cubit.save : null,
                        child: Text(
                          'Save',
                          style: TextStyle(
                            color: state.canSave
                                ? AppColors.primary
                                : AppColors.textMuted,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              TextField(
                controller: _name,
                onChanged: cubit.setName,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(color: Colors.white, fontSize: 18),
                decoration: _inputDecoration(
                  hint: 'Playlist name',
                ).copyWith(prefixIcon: const Icon(Icons.auto_awesome_rounded)),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(child: _Heading('TRACKS THAT MATCH')),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: _segmentStyle,
                    segments: const [
                      ButtonSegment(value: true, label: Text('All')),
                      ButtonSegment(value: false, label: Text('Any')),
                    ],
                    selected: {state.rules.matchAll},
                    onSelectionChanged: (s) => cubit.setMatchAll(s.first),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                conditions.isEmpty
                    ? 'No conditions: every track in the library.'
                    : state.rules.matchAll
                    ? 'A track has to meet every condition.'
                    : 'A track has to meet at least one condition.',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < conditions.length; i++)
                _ConditionCard(
                  key: ValueKey(_keys[i]),
                  condition: conditions[i],
                  onChanged: (c) => cubit.updateCondition(i, c),
                  onRemove: () => _remove(cubit, i),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _add(cubit),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add condition'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const _Heading('ORDER AND LENGTH'),
              const SizedBox(height: 8),
              _OrderCard(rules: state.rules),
              const SizedBox(height: 24),
              _PreviewSection(state: state),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Conditions
// ---------------------------------------------------------------------------

class _ConditionCard extends StatefulWidget {
  const _ConditionCard({
    super.key,
    required this.condition,
    required this.onChanged,
    required this.onRemove,
  });

  final RuleCondition condition;
  final ValueChanged<RuleCondition> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ConditionCard> createState() => _ConditionCardState();
}

class _ConditionCardState extends State<_ConditionCard> {
  late final TextEditingController _value = TextEditingController(
    text: widget.condition.value,
  );

  @override
  void didUpdateWidget(_ConditionCard old) {
    super.didUpdateWidget(old);
    // The value is reset when the field changes kind.
    if (widget.condition.value != _value.text) {
      _value.text = widget.condition.value;
    }
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.condition;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _Dropdown<RuleField>(
                  value: c.field,
                  items: {for (final f in RuleField.values) f: f.label},
                  onChanged: (f) => widget.onChanged(c.copyWith(field: f)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 6,
                child: _Dropdown<RuleOp>(
                  value: c.op,
                  items: {for (final o in c.field.ops) o: o.labelFor(c.field)},
                  onChanged: (o) => widget.onChanged(c.copyWith(op: o)),
                ),
              ),
              IconButton(
                tooltip: 'Remove condition',
                onPressed: widget.onRemove,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: c.field.kind == RuleKind.bool
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: _segmentStyle,
                      segments: const [
                        ButtonSegment(value: true, label: Text('Yes')),
                        ButtonSegment(value: false, label: Text('No')),
                      ],
                      selected: {c.value != 'false'},
                      onSelectionChanged: (s) =>
                          widget.onChanged(c.copyWith(value: '${s.first}')),
                    ),
                  )
                : _valueField(c),
          ),
        ],
      ),
    );
  }

  Widget _valueField(RuleCondition c) {
    final numeric =
        !c.op.isRegex &&
        (c.field.kind == RuleKind.number ||
            c.op == RuleOp.inLastDays ||
            c.op == RuleOp.notInLastDays);
    return TextField(
      controller: _value,
      onChanged: (v) => widget.onChanged(c.copyWith(value: v)),
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: numeric
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.:]'))]
          : null,
      style: TextStyle(
        color: Colors.white,
        fontFamily: c.op.isRegex ? 'monospace' : null,
        fontSize: 15,
      ),
      decoration: _inputDecoration(hint: c.field.hint(c.op)).copyWith(
        suffixText: c.op == RuleOp.inLastDays || c.op == RuleOp.notInLastDays
            ? 'days'
            : null,
        suffixIcon: c.op.isRegex || c.field.kind == RuleKind.text
            ? _CaseToggle(
                on: c.caseSensitive,
                onChanged: (v) =>
                    widget.onChanged(c.copyWith(caseSensitive: v)),
              )
            : null,
      ),
    );
  }
}

/// "Aa": whether letter case matters.
class _CaseToggle extends StatelessWidget {
  const _CaseToggle({required this.on, required this.onChanged});
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: on ? 'Case matters' : 'Case is ignored',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onChanged(!on),
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: on
                ? AppColors.primary.withValues(alpha: 0.2)
                : Colors.transparent,
            border: Border.all(
              color: on ? AppColors.primary : AppColors.divider,
            ),
          ),
          child: Text(
            'Aa',
            style: TextStyle(
              color: on ? AppColors.primary : AppColors.textMuted,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Order and length
// ---------------------------------------------------------------------------

class _OrderCard extends StatefulWidget {
  const _OrderCard({required this.rules});
  final PlaylistRules rules;

  @override
  State<_OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends State<_OrderCard> {
  late final TextEditingController _limit = TextEditingController(
    text: widget.rules.limit?.toString() ?? '',
  );

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  String _directionLabel(RuleField field, bool desc) => switch (field.kind) {
    RuleKind.time => desc ? 'Newest first' : 'Oldest first',
    RuleKind.number => desc ? 'Highest first' : 'Lowest first',
    RuleKind.bool => desc ? 'Yes first' : 'No first',
    RuleKind.text => desc ? 'Z to A' : 'A to Z',
  };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<RulePlaylistEditorCubit>();
    final sort = widget.rules.sort;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 64,
                child: Text(
                  'Sort by',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              Expanded(
                child: _Dropdown<RuleField?>(
                  value: sort,
                  items: {
                    null: 'Album order',
                    for (final f in RuleField.values)
                      if (f != RuleField.any) f: f.label,
                  },
                  onChanged: cubit.setSort,
                ),
              ),
            ],
          ),
          if (sort != null)
            Padding(
              padding: const EdgeInsets.only(left: 64, bottom: 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: _segmentStyle,
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(_directionLabel(sort, false)),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(_directionLabel(sort, true)),
                  ),
                ],
                selected: {widget.rules.descending},
                onSelectionChanged: (s) => cubit.setDescending(s.first),
              ),
            ),
          Row(
            children: [
              const SizedBox(
                width: 64,
                child: Text(
                  'Keep',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _limit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (v) => cubit.setLimit(int.tryParse(v)),
                  style: const TextStyle(color: Colors.white),
                  decoration: _inputDecoration(
                    hint: 'all tracks',
                  ).copyWith(suffixText: 'tracks at most'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview
// ---------------------------------------------------------------------------

class _PreviewSection extends StatelessWidget {
  const _PreviewSection({required this.state});
  final RulePlaylistEditorState state;

  @override
  Widget build(BuildContext context) {
    final preview = state.preview;
    final Widget status;
    if (state.incomplete) {
      status = const _Note(
        icon: Icons.edit_note_rounded,
        text: 'Fill in every condition to see which tracks match.',
      );
    } else if (state.error != null) {
      status = _Note(
        icon: Icons.error_outline_rounded,
        text: state.error!,
        color: Colors.red.shade300,
      );
    } else {
      status = const SizedBox.shrink();
    }
    final stale = state.previewing || state.incomplete || state.error != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const _Heading('MATCHING TRACKS'),
            const SizedBox(width: 10),
            Expanded(
              child: preview != null && !state.incomplete && state.error == null
                  ? Text(
                      '${_formatCount(preview.trackCount)} '
                      '${preview.trackCount == 1 ? 'track' : 'tracks'} · '
                      '${_formatLength(preview.duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (state.previewing)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.5),
              ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Updates by itself whenever the library changes.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        status,
        if (preview != null)
          AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: stale ? 0.4 : 1,
            child: preview.tracks.isEmpty
                ? const _Note(
                    icon: Icons.music_off_rounded,
                    text: 'No tracks match these rules.',
                  )
                : Column(
                    children: [
                      for (final t in preview.tracks)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: SizedBox(
                            width: 40,
                            height: 40,
                            child: AlbumArt(song: t, size: 40),
                          ),
                          title: Text(
                            t.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            [
                              t.displayArtist,
                              if (t.date != null) t.date!,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      if (preview.trackCount > preview.tracks.length)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'and ${_formatCount(preview.trackCount - preview.tracks.length)} more',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

/// 1077 → 1,077.
String _formatCount(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

String _formatLength(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return '$h h $m min';
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: Colors.grey,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 1.2,
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    this.color = AppColors.textSecondary,
  });
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 13)),
        ),
      ],
    ),
  );
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButton<T>(
      value: value,
      isExpanded: true,
      dropdownColor: AppColors.surfaceHigh,
      underline: const SizedBox.shrink(),
      iconEnabledColor: AppColors.textSecondary,
      style: Theme.of(
        context,
      ).textTheme.bodyLarge?.copyWith(color: Colors.white, fontSize: 15),
      items: [
        for (final e in items.entries)
          DropdownMenuItem<T>(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => onChanged(v as T),
    );
  }
}

InputDecoration _inputDecoration({required String hint}) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(color: AppColors.textMuted),
  filled: true,
  fillColor: Colors.white.withValues(alpha: 0.04),
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.divider),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.divider),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.primary),
  ),
);

final ButtonStyle _segmentStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  foregroundColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected)
        ? Colors.white
        : AppColors.textSecondary,
  ),
  backgroundColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected)
        ? AppColors.primary.withValues(alpha: 0.85)
        : Colors.transparent,
  ),
  side: const WidgetStatePropertyAll(BorderSide(color: AppColors.divider)),
);
