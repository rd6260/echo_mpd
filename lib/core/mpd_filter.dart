/// Helpers for building MPD filter expressions.
///
/// See https://mpd.readthedocs.io/en/stable/protocol.html#filter-syntax.
/// Values inside a filter have to be quoted and `"`, `'` and `\` escaped.
/// The resulting expression is escaped once more by `dart_mpd` when it is sent
/// as a command argument.
abstract final class MpdFilter {
  static String escape(String value) =>
      value.replaceAllMapped(RegExp(r'''["'\\]'''), (m) => '\\${m[0]}');

  static String eq(String tag, String value) => '($tag == "${escape(value)}")';

  static String contains(String tag, String value) =>
      '($tag contains "${escape(value)}")';

  static String and(List<String> expressions) => expressions.length == 1
      ? expressions.single
      : '(${expressions.join(' AND ')})';
}
