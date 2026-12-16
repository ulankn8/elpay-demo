/// Push-уведомление, которое пришло или по которому нажали.
class PushMessage {
  const PushMessage({required this.title, required this.body, this.link});

  final String title, body;

  /// Куда вести по нажатию: путь приложения, например '/notices' или
  /// '/object'. null — просто открыть приложение.
  final String? link;
}

/// Push на телефоне. Контракт, а не класс: подмена реализации — одна строка
/// в `pushServiceProvider` (state/push.dart).
///
/// Боевая реализация — Firebase Cloud Messaging: он же доставляет и на
/// iOS через APNs. Ей нужны ключи проекта Firebase владельца (google-services.json,
/// GoogleService-Info.plist и ключ APNs) — порядок подключения в app/RELEASE.md.
/// Пока их нет, работает [NoPushService]: приложение не просит разрешения
/// и не регистрирует телефон, а уведомления видны в разделе «Уведомления».
abstract class PushService {
  /// 'android' или 'ios'; пустая строка — push на этой платформе нет.
  String get platform;

  /// Системный запрос разрешения на уведомления. true — разрешили.
  Future<bool> requestPermission();

  /// Токен телефона для сервера; null — push недоступны.
  Future<String?> token();

  /// Уведомления, по которым нажали (и пришедшие при открытом приложении).
  Stream<PushMessage> get messages;
}

class NoPushService implements PushService {
  const NoPushService();

  @override
  String get platform => '';

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<String?> token() async => null;

  @override
  Stream<PushMessage> get messages => const Stream.empty();
}
