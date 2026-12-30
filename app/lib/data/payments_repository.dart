import '../core/clock.dart';
import '../core/failure.dart';
import '../core/ids.dart';
import '../core/logger.dart';
import '../core/result.dart';
import 'models.dart';

/// Оплата. Реализаций две, выбирает `paymentsRepoProvider`:
///
///   * [StubPaymentsRepository] — демо: имитирует ответ процессинга и честно
///     сообщает об этом через [isStub], экран оплаты рисует по нему плашку;
///   * `ServerPaymentsRepository` — настоящая оплата через сервер
///     (`PAYMENTS_ENABLED=true`): деньги идут службе через приложение банка,
///     поэтому платёж создают на получателя — [payTo], а не [charge].
///
/// Что общего у обеих:
///   * [charge] возвращает [Result], а не бросает исключение;
///   * у каждой попытки есть [IdempotencyKey] — повтор по кнопке и повтор из
///     очереди идут с тем же ключом, поэтому шлюз не спишет деньги дважды;
///   * [status] существует потому, что боевой шлюз асинхронный: он отвечает
///     «принято», а исход приходит позже;
///   * [partialAmount] доезжает до репозитория, а не теряется в экране.
abstract class PaymentsRepository {
  /// Списание с выбранного способа оплаты: кошелёк, карта. [bills] пуст —
  /// платёж по реквизитам или QR, тогда сумму задаёт [partialAmount].
  Future<Result<PayResult>> charge({
    required List<Bill> bills,
    required String methodId,
    required IdempotencyKey key,
    double? partialAmount,
  });

  /// Платёж службе [to] через приложение банка.
  ///
  /// Обычный ответ — [PayStatus.pending]: платёж создан и ждёт денег, чем
  /// его оплатить — в [PayResult.order]. Повтор с тем же [key] вернёт тот же
  /// платёж. Служба не принимает оплату в приложении — `Fail(notFound)`.
  ///
  /// Заглушке получатель не важен: она проводит платёж как разовый.
  Future<Result<PayResult>> payTo(
    PayRecipient to, {
    required double amount,
    required IdempotencyKey key,
  }) =>
      charge(bills: const [], methodId: '', key: key, partialAmount: amount);

  /// Службы (id из каталога), которые уже принимают оплату в приложении.
  Future<Result<Set<String>>> readyServices() async => const Ok({});

  /// Чем кончилась попытка [key]. Боевой шлюз отвечает по ключу, поэтому
  /// экран может дождаться исхода после обрыва связи или перезапуска.
  /// Про незнакомый ключ — `Fail(notFound)`.
  Future<Result<PayResult>> status(IdempotencyKey key);

  /// Это заглушка, а не боевой шлюз. Экран обязан предупредить.
  bool get isStub;

  /// ПЕРЕХОДНАЯ ОБЁРТКА для features/payments/pay_flow.dart и
  /// test/payment_flow_test.dart: они пока разбирают [PayResult] напрямую.
  ///
  /// Ключ здесь выдаётся на КАЖДЫЙ вызов, поэтому защиты от двойного
  /// списания у этого пути нет — ровно поэтому он и должен уйти вместе
  /// с переводом pay_flow на [charge] (его автор — соседняя лана).
  Future<PayResult> pay({
    required List<Bill> bills,
    required String methodId,
    double? partialAmount,
  }) async {
    final result = await charge(
      bills: bills,
      methodId: methodId,
      key: IdempotencyKey.create('payments.pay'),
      partialAmount: partialAmount,
    );
    return result.fold(
      (value) => value,
      // Старый путь умеет показать только reason — отдаём ему текст ошибки,
      // иначе снек у пользователя оказывается пустым.
      (failure) => PayResult(PayStatus.declined, reason: failure.message),
    );
  }
}

class StubPaymentsRepository extends PaymentsRepository {
  StubPaymentsRepository({
    Clock? clock,
    this.latency = const Duration(milliseconds: 1400),
  }) : _clock = clock ?? systemClock;

  /// Сколько «думает» процессинг. В тестах — `Duration.zero`.
  final Duration latency;

  final Clock _clock;

  static const _tag = 'payments';

  /// Исходы попыток по ключу идемпотентности — в памяти: перезапуск их
  /// забывает, и это ограничение заглушки, а не контракта. Повтор с тем же ключом
  /// получает ТОТ ЖЕ результат и тот же номер квитанции — это и есть
  /// защита от двойного списания, которую обязан иметь и боевой шлюз.
  final Map<String, PayResult> _attempts = {};

  /// Счётчик номеров квитанций — чтобы они не совпадали в пределах секунды.
  int _issued = 0;

  @override
  bool get isStub => true;

  @override
  Future<Result<PayResult>> charge({
    required List<Bill> bills,
    required String methodId,
    required IdempotencyKey key,
    double? partialAmount,
  }) async {
    final known = _attempts[key.value];
    if (known != null) {
      Log.i(_tag, 'повтор попытки ${key.value} — отдаём прошлый результат');
      return Ok(known);
    }

    final total = bills.fold<double>(0, (sum, b) => sum + b.amount);
    if (partialAmount != null) {
      if (partialAmount <= 0) {
        return const Fail(
          AppFailure.validation('сумма должна быть больше нуля', field: 'amount'),
        );
      }
      if (bills.length > 1) {
        return const Fail(AppFailure.validation(
          'частичная сумма возможна только по одному начислению',
          field: 'amount',
        ));
      }
      if (bills.isNotEmpty && partialAmount > total + 0.01) {
        return const Fail(
          AppFailure.validation('сумма больше начисления', field: 'amount'),
        );
      }
    }
    if (methodId.isEmpty) {
      Log.w(_tag, 'способ оплаты не выбран — боевой шлюз такой запрос отклонит');
    }

    await Future<void>.delayed(latency);

    // Ветки declined/offline заглушка не воспроизводит — она всегда отвечает
    // успехом. Это известная дыра: пока нет шлюза, обработка отказа в экранах
    // непроверена, и закрывается она вместе с боевой реализацией.
    final result = PayResult(PayStatus.success, receiptNo: _nextReceiptNo());
    _attempts[key.value] = result;
    Log.i(_tag,
        'заглушка провела платёж ${key.value} на ${partialAmount ?? total} в ${_clock()}');
    return Ok(result);
  }

  @override
  Future<Result<PayResult>> status(IdempotencyKey key) async {
    final known = _attempts[key.value];
    if (known == null) {
      return Fail(AppFailure.notFound('о попытке ${key.value} ничего не известно'));
    }
    return Ok(known);
  }

  /// ЕДИНСТВЕННОЕ место, где номер квитанции выдумывается клиентом.
  ///
  /// В бою номер выдаёт процессинг. Клиентский `'ЭП-${DateTime.now().millisecond}'`
  /// до прода доживать не должен: в пределах секунды номера совпадают, и
  /// сверка с выпиской по такому номеру невозможна. Счётчик здесь — чтобы
  /// хотя бы в демо номера не повторялись и были предсказуемы в тестах.
  String _nextReceiptNo() => 'ЭП-${205100 + ++_issued}';
}
