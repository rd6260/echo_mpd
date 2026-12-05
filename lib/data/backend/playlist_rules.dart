import 'package:equatable/equatable.dart';

/// Rules of a rule-based playlist on an Echo server: the server keeps the
/// playlist filled with the tracks that match, and updates it when the library
/// changes. Mirrors the daemon's JSON (docs/API.md, "Rule-based playlists").
class PlaylistRules extends Equatable {
  const PlaylistRules({
    this.matchAll = true,
    this.conditions = const [],
    this.sort,
    this.descending = false,
    this.limit,
  });

  /// A track must meet all conditions (true) or any one of them.
  final bool matchAll;
  final List<RuleCondition> conditions;
  final RuleField? sort;
  final bool descending;
  final int? limit;

  factory PlaylistRules.fromJson(Map<String, dynamic> json) {
    final sort = json['sort'];
    return PlaylistRules(
      matchAll: json['match'] != 'any',
      conditions: [
        for (final c in (json['conditions'] as List? ?? const []))
          if (RuleCondition.tryParse(c as Map<String, dynamic>) case final r?)
            r,
      ],
      sort: sort is Map ? RuleField.fromName(sort['by'] as String?) : null,
      descending: sort is Map && sort['desc'] == true,
      limit: (json['limit'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'match': matchAll ? 'all' : 'any',
    'conditions': [for (final c in conditions) c.toJson()],
    if (sort != null) 'sort': {'by': sort!.name, 'desc': descending},
    if (limit != null && limit! > 0) 'limit': limit,
  };

  PlaylistRules copyWith({
    bool? matchAll,
    List<RuleCondition>? conditions,
    RuleField? Function()? sort,
    bool? descending,
    int? Function()? limit,
  }) => PlaylistRules(
    matchAll: matchAll ?? this.matchAll,
    conditions: conditions ?? this.conditions,
    sort: sort != null ? sort() : this.sort,
    descending: descending ?? this.descending,
    limit: limit != null ? limit() : this.limit,
  );

  /// One line for lists: "genre matches rock · date matches ^199".
  String get summary {
    if (conditions.isEmpty) return 'All tracks';
    return conditions.map((c) => c.summary).join(matchAll ? ' · ' : ' or ');
  }

  @override
  List<Object?> get props => [matchAll, conditions, sort, descending, limit];
}

enum RuleKind { text, number, time, bool }

enum RuleField {
  any('Any text', RuleKind.text, 'any'),
  title('Title', RuleKind.text, 'title'),
  artist('Artist', RuleKind.text, 'artist'),
  album('Album', RuleKind.text, 'album'),
  albumArtist('Album artist', RuleKind.text, 'album_artist'),
  genre('Genre', RuleKind.text, 'genre'),
  date('Date', RuleKind.text, 'date'),
  path('File path', RuleKind.text, 'path'),
  codec('Format', RuleKind.text, 'codec'),
  year('Year', RuleKind.number, 'year'),
  duration('Duration', RuleKind.number, 'duration'),
  trackNo('Track number', RuleKind.number, 'track_no'),
  discNo('Disc number', RuleKind.number, 'disc_no'),
  bitrate('Bitrate (kbit/s)', RuleKind.number, 'bitrate'),
  playCount('Play count', RuleKind.number, 'play_count'),
  addedAt('Date added', RuleKind.time, 'added_at'),
  lastPlayed('Last played', RuleKind.time, 'last_played'),
  favorite('Favorite', RuleKind.bool, 'favorite');

  const RuleField(this.label, this.kind, this.name);
  final String label;
  final RuleKind kind;

  /// As the server spells it.
  final String name;

  static RuleField? fromName(String? name) {
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }

  List<RuleOp> get ops => switch (kind) {
    RuleKind.text => const [
      RuleOp.matches,
      RuleOp.notMatches,
      RuleOp.isEqual,
      RuleOp.isNot,
    ],
    RuleKind.number => const [
      RuleOp.isEqual,
      RuleOp.isNot,
      RuleOp.lessThan,
      RuleOp.greaterThan,
      RuleOp.matches,
      RuleOp.notMatches,
    ],
    RuleKind.time => const [
      RuleOp.inLastDays,
      RuleOp.notInLastDays,
      RuleOp.lessThan,
      RuleOp.greaterThan,
      RuleOp.isEqual,
      RuleOp.matches,
    ],
    RuleKind.bool => const [RuleOp.isEqual],
  };

  /// Example value, shown as the field's hint.
  String hint(RuleOp op) => switch ((kind, op)) {
    (_, RuleOp.matches || RuleOp.notMatches) => switch (this) {
      RuleField.date => '^199',
      RuleField.genre => 'rock|metal',
      RuleField.addedAt || RuleField.lastPlayed => '^2024-0[6-8]',
      RuleField.year => r'^19[89]\d$',
      _ => 'regular expression',
    },
    (RuleKind.time, RuleOp.inLastDays || RuleOp.notInLastDays) => '30',
    (RuleKind.time, _) => '2024-05-21',
    (RuleKind.number, _) => this == RuleField.duration ? '4:30' : '2000',
    _ => '',
  };
}

enum RuleOp {
  matches('matches', 'matches'),
  notMatches('doesn\'t match', 'not_matches'),
  isEqual('is', 'is'),
  isNot('is not', 'is_not'),
  lessThan('less than', 'less_than'),
  greaterThan('greater than', 'greater_than'),
  inLastDays('in the last … days', 'in_last_days'),
  notInLastDays('not in the last … days', 'not_in_last_days');

  const RuleOp(this.label, this.name);
  final String label;
  final String name;

  /// Words for times ("before", "after").
  String labelFor(RuleField field) => field.kind == RuleKind.time
      ? switch (this) {
          RuleOp.lessThan => 'before',
          RuleOp.greaterThan => 'after',
          RuleOp.isEqual => 'on',
          _ => label,
        }
      : label;

  bool get isRegex => this == RuleOp.matches || this == RuleOp.notMatches;

  static RuleOp? fromName(String? name) {
    // The server also accepts these spellings.
    if (name == 'before') return RuleOp.lessThan;
    if (name == 'after') return RuleOp.greaterThan;
    for (final o in values) {
      if (o.name == name) return o;
    }
    return null;
  }
}

class RuleCondition extends Equatable {
  const RuleCondition({
    required this.field,
    required this.op,
    this.value = '',
    this.caseSensitive = false,
  });

  final RuleField field;
  final RuleOp op;
  final String value;
  final bool caseSensitive;

  static RuleCondition? tryParse(Map<String, dynamic> json) {
    final field = RuleField.fromName(json['field'] as String?);
    final op = RuleOp.fromName(json['op'] as String?);
    if (field == null || op == null) return null;
    final v = json['value'];
    return RuleCondition(
      field: field,
      op: op,
      value: v == null ? '' : '$v',
      caseSensitive: json['case_sensitive'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'field': field.name,
    'op': op.name,
    'value': value,
    if (caseSensitive) 'case_sensitive': true,
  };

  RuleCondition copyWith({
    RuleField? field,
    RuleOp? op,
    String? value,
    bool? caseSensitive,
  }) {
    final f = field ?? this.field;
    // Keep the operator if the new field allows it.
    var o = op ?? this.op;
    if (!f.ops.contains(o)) o = f.ops.first;
    return RuleCondition(
      field: f,
      op: o,
      value: field != null && field.kind != this.field.kind
          ? (f.kind == RuleKind.bool ? 'true' : '')
          : value ?? this.value,
      caseSensitive: caseSensitive ?? this.caseSensitive,
    );
  }

  String get summary {
    final v = switch ((field.kind, op)) {
      (RuleKind.bool, _) => value == 'true' ? 'yes' : 'no',
      (_, RuleOp.inLastDays || RuleOp.notInLastDays) => value,
      _ => value.isEmpty ? '(empty)' : value,
    };
    final opText = switch (op) {
      RuleOp.inLastDays => 'in the last $v days',
      RuleOp.notInLastDays => 'not in the last $v days',
      _ => '${op.labelFor(field)} $v',
    };
    return '${field.label.toLowerCase()} $opText';
  }

  @override
  List<Object?> get props => [field, op, value, caseSensitive];
}
