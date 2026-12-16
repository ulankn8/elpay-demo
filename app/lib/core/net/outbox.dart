import 'dart:convert';

import '../cache/local_store.dart';
import '../logger.dart';

/// Операция, которую не удалось выполнить из-за сети: ждёт своей очереди.
class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.kind,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError = '',
  });

  final String id;

  /// Что это за операция: 'connect_account', 'disconnect_account', 'payment'.
  final String kind;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String lastError;

  OutboxItem retried(String error) => OutboxItem(
        id: id,
        kind: kind,
        payload: payload,
        createdAt: createdAt,
        attempts: attempts + 1,
        lastError: error,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
        'attempts': attempts,
        'lastError': lastError,
      };

  static OutboxItem fromJson(Map<String, dynamic> j) => OutboxItem(
        id: j['id'] as String,
        kind: j['kind'] as String,
        payload: (j['payload'] as Map?)?.cast<String, dynamic>() ?? const {},
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime(2026),
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
        lastError: j['lastError'] as String? ?? '',
      );
}

/// Очередь отложенных операций. Пока сети нет, действия пользователя
/// не теряются: они ложатся сюда и уходят, когда связь появится.
class Outbox {
  Outbox(this._store, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final LocalStore _store;
  final DateTime Function() _clock;
  static const _maxAttempts = 5;

  List<OutboxItem> get items =>
      (_store.readList(CacheKeys.outbox) ?? const []).map(OutboxItem.fromJson).toList();

  bool get isEmpty => items.isEmpty;
  int get length => items.length;

  Future<void> add(OutboxItem item) async {
    final next = [...items, item];
    await _save(next);
    Log.i('outbox', 'в очередь: ${item.kind} (${next.length} шт.)');
  }

  Future<void> remove(String id) async {
    await _save(items.where((i) => i.id != id).toList());
  }

  /// Пытается выполнить всё, что накопилось. [send] возвращает true,
  /// если операция прошла, false — если не прошла (остаётся в очереди, пока
  /// не исчерпает попытки), и null — если операция не его: её разгрузит
  /// другой владелец, попытка не засчитывается. Раньше «не моё» считалось
  /// неудачей, и после пяти разгрузок счетов чужая операция пропадала молча.
  Future<int> flush(Future<bool?> Function(OutboxItem item) send) async {
    final queue = items;
    if (queue.isEmpty) return 0;

    var done = 0;
    final left = <OutboxItem>[];
    for (final item in queue) {
      try {
        final sent = await send(item);
        if (sent == null) {
          left.add(item);
          continue;
        }
        if (sent) {
          done++;
          continue;
        }
        final retried = item.retried('не прошло');
        if (retried.attempts < _maxAttempts) left.add(retried);
      } catch (e, st) {
        Log.e('outbox', 'ошибка отправки ${item.kind}', e, st);
        final retried = item.retried('$e');
        if (retried.attempts < _maxAttempts) left.add(retried);
      }
    }
    // Перезаписывать ключ СНИМКОМ нельзя: пока шла отправка (запрос в
    // полёте — это сотни миллисекунд, а с повторами и секунды), офлайн-ветки
    // репозитория могли положить в очередь новые операции. Снимок их не
    // знает, и операция исчезала молча: пользователю сказали «отправим,
    // когда появится сеть», а в очереди пусто.
    //
    // Дедупликация по id обязательна: когда сеть пропадает посреди
    // разгрузки, отправка сама кладёт тот же элемент заново (id
    // детерминированы — 'connect-<id>' / 'disconnect-<id>'), и без фильтра
    // он вернулся бы дублем к своему же повтору из [left].
    final processed = {for (final i in queue) i.id};
    final added = [
      for (final i in items)
        if (!processed.contains(i.id)) i,
    ];
    await _save([...left, ...added]);
    Log.i('outbox', 'отправлено $done, осталось ${left.length + added.length}');
    return done;
  }

  Future<void> clear() => _store.remove(CacheKeys.outbox);

  Future<void> _save(List<OutboxItem> list) async {
    // Отметка — момент записи, а не дата последнего элемента: по ней
    // решается, не пора ли выбросить залежавшуюся очередь.
    final now = _clock();
    await _store.writeJson(CacheKeys.outbox, list.map((i) => i.toJson()).toList(), now: now);
  }

  /// Для отладки: что лежит в очереди.
  String describe() => jsonEncode(items.map((i) => {'kind': i.kind, 'attempts': i.attempts}).toList());
}
