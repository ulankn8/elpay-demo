import 'package:flutter/foundation.dart';

/// Версия приложения «1.2.3» — сравнение по числам, а не строкой:
/// строкой «1.10.0» оказалась бы меньше «1.9.0».
@immutable
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, [this.minor = 0, this.patch = 0]);

  final int major, minor, patch;

  /// «1.2.3», «1.2», «1.2.3+45» (номер сборки отбрасывается). Мусор — null.
  static AppVersion? tryParse(String? raw) {
    final m = RegExp(r'^\s*v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:[+-].*)?\s*$').firstMatch(raw ?? '');
    if (m == null) return null;
    return AppVersion(int.parse(m.group(1)!), int.parse(m.group(2) ?? '0'), int.parse(m.group(3) ?? '0'));
  }

  @override
  int compareTo(AppVersion o) =>
      major != o.major ? major.compareTo(o.major) : (minor != o.minor ? minor.compareTo(o.minor) : patch.compareTo(o.patch));

  bool operator <(AppVersion o) => compareTo(o) < 0;
  bool operator >(AppVersion o) => compareTo(o) > 0;

  @override
  bool operator ==(Object other) => other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// Что изменилось в версии — на двух языках.
@immutable
class ReleaseNotes {
  const ReleaseNotes({required this.version, required this.notes});

  final AppVersion version;

  /// Язык → пункты списка.
  final Map<String, List<String>> notes;

  List<String> forLocale(String locale) => notes[locale] ?? notes['ru'] ?? const [];
}

/// Файл с версиями, который приложение читает при запуске
/// (`app-version.json` на сайте, позже — с сервера или Remote Config).
///
/// ```json
/// {"latest": "1.1.0", "minSupported": "1.0.0",
///  "stores": {"android": "https://play.google.com/…", "ios": "https://apps.apple.com/…"},
///  "releases": [{"version": "1.1.0", "notes": {"ru": ["…"], "ky": ["…"]}}]}
/// ```
@immutable
class UpdateManifest {
  const UpdateManifest({required this.latest, required this.minSupported, this.stores = const {}, this.releases = const []});

  final AppVersion latest;

  /// Ниже этой версии приложение не работает: сервер изменился, старый
  /// клиент сломается на платеже. Такие версии обязаны обновиться.
  final AppVersion minSupported;

  /// Платформа ('android', 'ios') → ссылка на страницу в магазине.
  final Map<String, String> stores;

  final List<ReleaseNotes> releases;

  ReleaseNotes? notesFor(AppVersion v) {
    for (final r in releases) {
      if (r.version == v) return r;
    }
    return null;
  }

  static UpdateManifest? fromJson(Map<String, dynamic> j) {
    final latest = AppVersion.tryParse(j['latest'] as String?);
    if (latest == null) return null;
    final min = AppVersion.tryParse(j['minSupported'] as String?) ?? const AppVersion(0);
    return UpdateManifest(
      latest: latest,
      // Обязательная версия выше последней — опечатка в файле: всех
      // заперло бы на экране «обновите», а обновляться некуда.
      minSupported: min > latest ? latest : min,
      stores: {
        for (final e in ((j['stores'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}).entries)
          if (e.value is String && (e.value as String).startsWith('http')) e.key: e.value as String,
      },
      releases: [
        for (final r in (j['releases'] as List? ?? const []))
          if (r is Map && AppVersion.tryParse(r['version'] as String?) != null)
            ReleaseNotes(
              version: AppVersion.tryParse(r['version'] as String?)!,
              notes: {
                for (final e in ((r['notes'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}).entries)
                  e.key: [for (final x in (e.value as List? ?? const [])) '$x'],
              },
            ),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'latest': '$latest',
        'minSupported': '$minSupported',
        'stores': stores,
        'releases': [
          for (final r in releases) {'version': '${r.version}', 'notes': r.notes},
        ],
      };
}

/// Что показать человеку.
sealed class UpdateDecision {
  const UpdateDecision();
}

/// Ничего: версия свежая или файл не прочитался.
class NoUpdate extends UpdateDecision {
  const NoUpdate();
}

/// Есть новая версия — плашка «Доступна новая версия», её можно закрыть.
class SoftUpdate extends UpdateDecision {
  const SoftUpdate(this.latest, this.notes);
  final AppVersion latest;
  final ReleaseNotes? notes;
}

/// Версия ниже обязательной — экран «Обновите приложение», дальше не пускает.
class ForceUpdate extends UpdateDecision {
  const ForceUpdate(this.latest);
  final AppVersion latest;
}

/// Что показать для версии [current] по файлу [manifest].
///
/// [skipped] — версия, плашку о которой человек уже закрыл: про неё больше
/// не напоминаем, про следующую — напомним.
UpdateDecision decideUpdate({required AppVersion current, required UpdateManifest? manifest, AppVersion? skipped}) {
  if (manifest == null) return const NoUpdate();
  if (current < manifest.minSupported) return ForceUpdate(manifest.latest);
  if (current < manifest.latest && (skipped == null || skipped < manifest.latest)) {
    return SoftUpdate(manifest.latest, manifest.notesFor(manifest.latest));
  }
  return const NoUpdate();
}

/// Показать ли «Что нового» после обновления: версия выросла с прошлого
/// запуска, и для неё есть описание. Первый запуск после установки
/// ([lastSeen] == null) — не обновление, новичку список изменений не нужен.
ReleaseNotes? whatsNew({required AppVersion current, required AppVersion? lastSeen, required UpdateManifest? manifest}) {
  if (lastSeen == null || !(current > lastSeen)) return null;
  return manifest?.notesFor(current);
}
