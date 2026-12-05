import 'package:echo_mpd/data/backend/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round-trips the server\'s JSON', () {
    final json = {
      'match': 'any',
      'conditions': [
        {'field': 'genre', 'op': 'matches', 'value': 'rock|metal'},
        {
          'field': 'title',
          'op': 'not_matches',
          'value': 'live',
          'case_sensitive': true,
        },
        {'field': 'added_at', 'op': 'after', 'value': '2024-01-01'},
        {'field': 'favorite', 'op': 'is', 'value': true},
      ],
      'sort': {'by': 'added_at', 'desc': true},
      'limit': 50,
    };
    final rules = PlaylistRules.fromJson(json);
    expect(rules.matchAll, isFalse);
    expect(rules.conditions, hasLength(4));
    expect(rules.conditions[1].caseSensitive, isTrue);
    expect(rules.conditions[2].op, RuleOp.greaterThan);
    expect(rules.conditions[3].value, 'true');
    expect(rules.sort, RuleField.addedAt);
    expect(rules.descending, isTrue);
    expect(rules.limit, 50);
    expect(PlaylistRules.fromJson(rules.toJson()), rules);
    expect(rules.toJson()['conditions'][2], {
      'field': 'added_at',
      'op': 'greater_than',
      'value': '2024-01-01',
    });
  });

  test('skips conditions this version does not know', () {
    final rules = PlaylistRules.fromJson({
      'conditions': [
        {'field': 'mood', 'op': 'is', 'value': 'happy'},
        {'field': 'year', 'op': 'less_than', 'value': 2000},
      ],
    });
    expect(rules.matchAll, isTrue);
    expect(rules.conditions.single.field, RuleField.year);
    expect(rules.conditions.single.value, '2000');
  });

  test('changing the field keeps what still makes sense', () {
    const c = RuleCondition(
      field: RuleField.artist,
      op: RuleOp.notMatches,
      value: 'abc',
    );
    // Text to text: operator and value stay.
    expect(c.copyWith(field: RuleField.genre).op, RuleOp.notMatches);
    expect(c.copyWith(field: RuleField.genre).value, 'abc');
    // Text to time: the value no longer fits.
    final t = c.copyWith(field: RuleField.addedAt);
    expect(RuleField.addedAt.ops, contains(t.op));
    expect(t.value, '');
    // To a yes/no field.
    final f = c.copyWith(field: RuleField.favorite);
    expect(f.op, RuleOp.isEqual);
    expect(f.value, 'true');
  });

  test('summaries', () {
    const rules = PlaylistRules(
      conditions: [
        RuleCondition(
          field: RuleField.genre,
          op: RuleOp.matches,
          value: 'rock',
        ),
        RuleCondition(
          field: RuleField.addedAt,
          op: RuleOp.inLastDays,
          value: '30',
        ),
        RuleCondition(
          field: RuleField.year,
          op: RuleOp.lessThan,
          value: '1990',
        ),
        RuleCondition(
          field: RuleField.lastPlayed,
          op: RuleOp.lessThan,
          value: '2024',
        ),
      ],
    );
    expect(
      rules.summary,
      'genre matches rock · date added in the last 30 days · '
      'year less than 1990 · last played before 2024',
    );
    expect(const PlaylistRules().summary, 'All tracks');
  });
}
