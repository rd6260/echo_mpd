import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The order of the main screen's tabs, as the user arranged them.
class TabOrderCubit extends Cubit<List<MainTab>> {
  TabOrderCubit({required SettingsRepository settings})
    : _settings = settings,
      super(MainTab.values) {
    _load();
  }

  final SettingsRepository _settings;

  Future<void> _load() async {
    final saved = await _settings.loadTabOrder();
    if (!isClosed && saved != null) emit(normalize(saved));
  }

  /// Every tab once: unknown names dropped, tabs added since appended.
  static List<MainTab> normalize(List<String> names) {
    final tabs = <MainTab>[];
    for (final n in names) {
      for (final t in MainTab.values) {
        if (t.name == n && !tabs.contains(t)) tabs.add(t);
      }
    }
    return [...tabs, ...MainTab.values.where((t) => !tabs.contains(t))];
  }

  void move(int from, int to) {
    final tabs = [...state];
    final tab = tabs.removeAt(from);
    tabs.insert(to > from ? to - 1 : to, tab);
    _set(tabs);
  }

  void reset() => _set(MainTab.values);

  void _set(List<MainTab> tabs) {
    emit(List.unmodifiable(tabs));
    _settings.saveTabOrder([for (final t in tabs) t.name]);
  }
}
