import 'package:flutter/widgets.dart';

import '../billing_period.dart';
import '../format.dart';

/// Строки приложения. Два языка: русский и кыргызский.
/// Типизированно — без кодогенерации, чтобы перевод нельзя было забыть:
/// новая строка не скомпилируется, пока не появится в обоих классах.
abstract class S {
  static S of(BuildContext context) => Localizations.of<S>(context, S)!;
  static const delegate = _SDelegate();

  String get langName;

  // Общее
  String get appName;
  String get byElbagar;
  String get cont;
  String get cancel;
  String get save;
  String get ready;
  String get back;
  String get close;
  String get details;
  String get pay;
  String get payAll;
  String get selected;
  String get selectAll;
  String get unselectAll;
  String get total;
  String get som;
  String get skip;

  // Приветствие и вход
  String get welcomeTitle;
  String get welcomeLead;
  String get welcomeCity;
  String get start;
  String get haveAccount;
  String get loginTitle;
  String get loginLead;
  String get byPhone;
  String get byEmail;
  String get byTelegram;
  String get phoneLabel;
  String get phoneHint;
  String get emailLabel;
  String get emailHint;
  String get getCode;
  String get telegramLead;
  String get openTelegram;
  String get telegramWait;
  String get telegramDone;
  String get phoneError;
  String get emailError;
  String get agreement;

  // Код
  String get otpTitle;
  String otpSentPhone(String to);
  String otpSentEmail(String to);
  String get otpChange;
  String get otpDemo;
  String get otpPaste;
  String otpResendIn(String time);
  String get otpResend;
  String get otpChecking;
  String get otpWrong;
  String get otpWrongReal;
  String get otpOld;
  String otpWait(int minutes);
  String get otpNotSent;
  String get contactTaken;
  String get loginClosed;
  String get nameError;
  String get otpOk;

  // Знакомство
  String get setupTitle;
  String get setupLead;
  String get nameLabel;
  String get nameHint;
  String get addressLabel;
  String get addressHint;
  String get cityLabel;
  String get finish;

  // Вкладки
  String get tabHome;
  String get tabPayments;
  String get tabReports;
  String get tabProfile;

  // Главная
  String hello(String name);
  String get toPay;
  String get billsWord;
  String billsCount(int n);
  String paidOf(int paid, int all);
  String get allPaid;
  String get newPayment;
  String get noBillsTitle;
  String get noBillsLead;
  String get soonHere;

  // Счета и детали
  String get billsTitle;
  String get period;
  String get dueDate;
  String get account;
  String get object;
  String get howCharged;
  String get requisites;
  String get requisitesHint;
  String get payments;
  String get recipient;
  String get inn;
  String get bank;
  String get bik;
  String get settlementAccount;
  String get purpose;
  String get copied;
  String get overdue;
  String dueInDays(int n);
  String get dueToday;

  // Оплата
  String get checkoutTitle;
  String get checkoutOne;
  String get whatFor;
  String get payMethod;
  String get walletBalance;
  String get paidTitle;
  String get paidLead;
  String get done;
  String get shareReceipts;
  String get paymentsStub;

  // Профиль
  String get profileTitle;
  String get personal;
  String get security;
  String get appSection;
  String get theme;
  String get themeSystem;
  String get themeLight;
  String get themeDark;
  String get language;
  String get logout;
  String get logoutConfirm;
  String get version;

  // Платежи, история, отчёты, профиль
  String get paymentsTitle;
  String get walletTitle;
  String get topUp;
  String get topUpTitle;
  String get topUpDone;
  String get newPaymentLead;
  String get qrPay;
  String get qrPayLead;
  String get catalogTitle;
  String get methodsTitle;
  String get addCard;
  String get historyTitle;
  String get historyLead;
  String get autopayTitle;
  String get autopayLead;
  String get autopayOn;
  String get autopayOff;
  String get chooseProvider;
  String get searchHint;
  String get amountLabel;
  String get checkAccount;
  String get accountError;
  String get amountError;
  String get confirmTitle;
  String get qrLead;
  String get qrDemoBtn;
  String get qrFound;
  String get cameraStub;
  String get historyEmpty;
  String get receiptTitle;
  String get receiptNo;
  String get paidAt;
  String get methodLabel;
  String get share;
  String get savePdf;
  String get repeatPay;
  String get filterAll;
  String get nothingFound;
  String get reportsTitle;
  String get periodMonth;
  String get periodYear;
  String get periodPrev;
  String get periodNext;
  String get spentTotal;
  String get byCategory;
  String get byObject;
  String get exportCsv;
  String get noDataPeriod;
  String paymentsCount(int n);
  String get vsPrevMore;
  String get vsPrevLess;
  String get personalData;
  String get personalLead;
  String get objectsTitle;
  String get objectsLead;
  String get accountsTitle;
  String get accountsLead;
  String get addressesTitle;
  String get addressesLead;
  String get familyTitle;
  String get familyLead;
  String get notifyTitle;
  String get notifyLead;
  String get securityTitle;
  String get securityLead;
  String get tariffsTitle;
  String get tariffsLead;
  String get supportTitle;
  String get supportLead;
  String get deleteAccount;
  String get pinTitle;
  String get pinLead;
  String get faceId;
  String get confirmBig;
  String get devicesTitle;
  String get logoutAll;
  String get thisDevice;
  String get notifyBills;
  String get notifyOutages;
  String get notifyMarket;
  String get quietHours;
  String get invite;
  String get canPay;
  String get canView;
  String get removeWord;
  String get editWord;
  String get addWord;
  String get nothingYet;
  String get soonWord;

  // Названия категорий
  String catName(String c);

  // Профиль: объекты, счета, семья, безопасность
  String get saved;
  String get nameFull;
  String get phoneChange;
  String get phoneChangeLead;
  String get objectName;
  String get objectAddressLabel;
  String get newObject;
  String get editObject;
  String get deleteObjectConfirm;
  String get addAccountTitle;
  String get accountNumber;
  String get chooseObject;
  String get deleteAccountConfirm;
  String get accountAdded;
  String get addressTitleLabel;
  String get newAddress;
  String get deleteAddressConfirm;
  String get inviteMember;
  String get memberName;
  String get memberPhone;
  String get memberRole;
  String get memberRights;
  String get removeMemberConfirm;
  String get inviteSent;
  String get pinOnMsg;
  String get pinOffMsg;
  String get pinEnter;
  String get pinRepeat;
  String get pinMismatch;
  String get devicesLead;
  String get logoutAllDone;
  String get revokeDevice;
  String get supportChat;
  String get supportCall;
  String get supportHours;
  String get deleteAccountLead;
  String get deleteAccountDone;
  String get tariffsNote;
  String get tariffsLead2;
  String get offer;
  String get myAccounts;
  String get objectBills;
  List<(String, String, String)> get tariffRows;

  // Счётчики в профиле
  String addressCount(int n);
  String membersCount(int n);
  String get sectionAccess;

  // Новая оплата
  String get newPaymentHint;

  // Разделы вкладки «Платежи»
  String get sectionHistoryAuto;

  // Безопасность
  String get confirmBigShort;
  String get confirmBigLead;
  String get pinFirst;

  // Уведомления и маркет
  String get noticesTitle;
  String get noticesEmpty;
  String get readAll;
  String get marketTitle;
  String get marketLead;
  String get myTickets;
  String get ticketsEmpty;
  String get buyTicket;
  String get ticketCount;
  String get ticketLess;
  String get ticketMore;
  String get ticketBought;
  String get showQr;
  String get ticketUsed;
  String get ticketReturn;
  String get ticketReturnConfirm;
  String get ticketReturned;
  String get eventSoon;
  String get seats;
  String get priceFrom;

  // Билеты
  String seatsCount(int n);

  /// Перевод демо-данных (названия поставщиков, подписи полей).
  /// Русский текст остаётся ключом — так данные не зависят от языка.
  String tr(String ru);

  // Автоплатёж в карточке счёта
  String autopayDay(int day);

  // Даты и сроки — у языков разный порядок слов, поэтому не в format.dart
  String daysWord(int n);
  String shortDueText(DateTime d);
  String longDateText(DateTime d);
  String monthTitleText(DateTime d);
  String dayMonthText(DateTime d);
  String periodText(DateTime d);

  // Главная v4 и новый путь оплаты
  String get payWord;
  String get payAllSum;
  String get dueBy;
  String get storiesMore;
  String storyStep(int i, int n);
  String get selectedAll;
  String get selectNone;
  String selectedOf(int n, int all);
  String get whatForTitle;
  String get address;
  String get payBy;
  String get toPayShort;
  String get payWithTitle;
  String get payWithLead;
  String get mainFromProfile;
  String get byRequisites;
  String get byRequisitesLead;
  String get byQrLead;
  String get whatPaying;
  String get whatPayingLead;
  String get otherRecipient;
  String get otherRecipientLead;
  String get saveAsMine;
  String saveAsMineLead(String obj);
  String get amountSom;
  String get connectAccount;
  String get connectAccountLead;
  String get payOnce;
  String get payOnceLead;
  String get allServices;

  // Подписи значков услуг
  String get svcWater;
  String get svcPower;
  String get svcTrash;
  String get svcKid;
  String get svcSchool;
  String get svcNet;
  String get svcGas;
  String get svcMobile;
  String get svcTax;

  // Подключение счетов, синхронизация, ошибки и офлайн
  String get connectTitle;
  String get connectLead;
  String get findByAccount;
  String get findByAccountLead;
  String get findByAddress;
  String get findByAddressLead;
  String get searchAccountHint;
  String get cityLabel2;
  String get streetLabel;
  String get houseLabel;
  String get flatLabel;
  String get searchAction;
  String get searching;
  String foundAccounts(int n);
  String get foundNothing;
  String get foundNothingLead;
  String get alreadyConnected;
  String get connectSelected;
  String get connectOne;
  String get accountHolder;
  String get lastCharge;
  String get noCharges;
  String get checkingAccount;
  String get confirmOwnership;
  String get confirmOwnershipLead;
  String get connectedOk;
  String connectedCount(int n);
  String get disconnectAccount;
  String get disconnectConfirm;
  String get disconnected;
  String get syncOk;
  String get syncPending;
  String get syncFailed;
  String syncedAt(String when);
  String get refreshAction;
  String get pullToRefresh;
  String get errorTitle;
  String get errorNetwork;
  String get errorNetworkLead;
  String get errorServer;
  String get errorNotFound;
  String get errorValidation;
  String get errorAuth;
  String get errorUnknown;
  String get retryAction;
  String get offlineBanner;
  String get offlineQueued;
  String get loadingData;

  // Подключение счёта: итоги
  String get chargedTotal;
  String get connectAnother;
  String get backToAccounts;

  // Демо-раздел профиля
  String get demoSection;
  String get demoOffline;
  String get demoOfflineLead;
  String get demoDataSource;
  String get demoDataMock;

  // Подключение счетов: предпросмотр, перенос, ошибки и пустые экраны
  String connectedPartly(int n, int all);
  String get connectPartlyLead;
  String connectFailedFor(String title);
  String get previewAction;
  String get previewTitle;
  String get previewLead;
  String get accountNoInvalid;
  String accountNoFormat(String hint);
  String get accountClosed;
  String get noObjectsTitle;
  String get noObjectsLead;
  String get createObjectAction;
  String get providerSearchHint;
  String get pendingConnect;
  String get pendingDisconnect;
  String get moveToObject;
  String get movedOk;
  String disconnectUnpaid(String sum);
  String get disconnectLastForObject;
  String get syncHint;
  String get retryOnlyFailed;
  String get pageNotFound;
  String get pageNotFoundLead;
  String get payPending;
  String get walletNotEnough;

  // Блокировка, биометрия, QR камерой
  String get lockTitle;
  String lockWrong(int left);
  String get lockForgot;
  String get lockForgotLead;
  String get lockedOut;
  String get bioUnlockReason;
  String get bioUnlockBtn;
  String bioPayReason(String sum);
  String get payConfirmPin;
  String get bioUnavailable;
  String get bioOnMsg;
  String get faceIdLead;
  String get cameraDenied;
  String get cameraNone;
  String get qrNotReceipt;
  String get qrUnknownProvider;
  String get qrBadAccount;
  String get qrTorch;

  // Обновления приложения
  String get updateForceTitle;
  String get updateForceLead;
  String get updateNow;
  String get updateLater;
  String updateSoftTitle(String v);
  String whatsNewTitle(String v);
  String get whatsNewOk;
  String get updateNoStore;

  // Оплата через банк
  String get payTest;
  String get payTestChip;
  String get payTestDone;
  String get payConfirmed;
  String get payDirect;
  String get paySeparate;
  String get payNotReady;
  String get payStarted;
  String get payOpen;
  String get paysOpenTitle;
  String get payService;
  String get payViaBank;
  String payUntil(String time);
  String get payPreparing;
  String get payWaiting;
  String get payWaitingLead;
  String get payPickBank;
  String get payOpenPage;
  String get payQrLead;
  String get payLinkFail;
  String get payNoLink;
  String get payChecking;
  String get payCheckingLead;
  String get payExpired;
  String get payExpiredLead;
  String get payFailed;
  String get payFailedLead;
  String get payRefunded;
  String get payRefundedLead;
  String get payAlready;
  String get payAlreadyLead;
  String get payAgain;
  String get payTooOften;
  String payOtherAmount(String sum);
  String get payNoBill;
  String get payOldAmount;
  String get payRefundedChip;
  String get payRefundedBill;
  String get payTicketsOff;
  String get autopayNone;
  String get autopayNoneLead;
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();
  @override
  bool isSupported(Locale locale) => ['ru', 'ky'].contains(locale.languageCode);
  @override
  Future<S> load(Locale locale) async =>
      locale.languageCode == 'ky' ? const SKy() : const SRu();
  @override
  bool shouldReload(_SDelegate old) => false;
}

class SRu implements S {
  const SRu();
  @override String get langName => 'Русский';
  @override String get appName => 'ElTolom';
  @override String get byElbagar => 'продукт ELBAGAR';
  @override String get cont => 'Продолжить';
  @override String get cancel => 'Отмена';
  @override String get save => 'Сохранить';
  @override String get ready => 'Готово';
  @override String get back => 'Назад';
  @override String get close => 'Закрыть';
  @override String get details => 'Детали';
  @override String get pay => 'Оплатить';
  @override String get payAll => 'Оплатить всё';
  @override String get selected => 'Выбрано';
  @override String get selectAll => 'Выбрать все';
  @override String get unselectAll => 'Снять все';
  @override String get total => 'Итого';
  @override String get som => 'сом';
  @override String get skip => 'Пропустить';

  @override String get welcomeTitle => 'Все платежи дома\u00A0— в\u00A0одном приложении';
  @override String get welcomeLead =>
      'Коммуналка, садик и школа — без квитанций и реквизитов. А об отключениях воды и света узнаёте заранее.';
  @override String get welcomeCity => 'Работаем в г. Ош · скоро другие города';
  @override String get start => 'Начать';
  @override String get haveAccount => 'У меня уже есть аккаунт';
  @override String get loginTitle => 'Вход в ElTolom';
  @override String get loginLead => 'Выберите удобный способ — код придёт за пару секунд.';
  @override String get byPhone => 'Телефон';
  @override String get byEmail => 'Почта';
  @override String get byTelegram => 'Telegram';
  @override String get phoneLabel => 'Номер телефона';
  @override String get phoneHint => '555 12 34 56';
  @override String get emailLabel => 'Электронная почта';
  @override String get emailHint => 'name@example.com';
  @override String get getCode => 'Получить код';
  @override String get telegramLead =>
      'Откройте бота @eltolom_bot и нажмите «Войти». Код придёт в чат — введите его на следующем шаге.';
  @override String get openTelegram => 'Открыть Telegram';
  @override String get telegramWait => 'Ждём подтверждения в Telegram…';
  @override String get telegramDone => 'Telegram подтвердил вход';
  @override String get phoneError => 'Нужно 9 цифр после +996';
  @override String get emailError => 'Проверьте адрес — например, name@example.com';
  @override String get agreement =>
      'Продолжая, вы соглашаетесь с офертой и политикой конфиденциальности';

  @override String get otpTitle => 'Введите код';
  @override String otpSentPhone(String to) => 'Отправили SMS на $to';
  @override String otpSentEmail(String to) => 'Отправили письмо на $to';
  @override String get otpChange => 'Изменить';
  @override String get otpDemo => 'Код в демо: 4815';
  @override String get otpPaste => 'Вставить';
  @override String otpResendIn(String time) => 'Отправить повторно через $time';
  @override String get otpResend => 'Отправить код ещё раз';
  @override String get otpChecking => 'Проверяем код…';
  @override String get otpWrong => 'Неверный код. В демо это 4815';
  @override String get otpWrongReal => 'Неверный код';
  @override String get otpOld => 'Код устарел. Запросите новый';
  @override String otpWait(int minutes) => 'Слишком часто. Попробуйте через $minutes мин';
  @override String get otpNotSent => 'Не удалось отправить код. Попробуйте позже';
  @override String get contactTaken => 'Этот номер уже у другого профиля';
  @override String get loginClosed => 'Вход временно закрыт. Попробуйте позже';
  @override String get nameError => 'Напишите, как к вам обращаться';
  @override String get otpOk => 'Код подтверждён';

  @override String get setupTitle => 'Давайте познакомимся';
  @override String get setupLead =>
      'Адрес нужен, чтобы подтягивать счета и предупреждать об отключениях именно у вас.';
  @override String get nameLabel => 'Фамилия и имя';
  @override String get nameHint => 'Токтогулова Айгерим';
  @override String get addressLabel => 'Улица, дом, квартира';
  @override String get addressHint => 'ул. Курманжан Датка, 212, кв. 14';
  @override String get cityLabel => 'Город';
  @override String get finish => 'Готово, открыть ElTolom';

  @override String get tabHome => 'Главная';
  @override String get tabPayments => 'Платежи';
  @override String get tabReports => 'Отчёты';
  @override String get tabProfile => 'Профиль';

  @override String hello(String name) => 'Салам, $name';
  @override String get toPay => 'К оплате';
  @override String get billsWord => 'Счета';
  @override String billsCount(int n) =>
      '$n ${plural3(n, 'счёт', 'счёта', 'счетов')}';
  @override String paidOf(int paid, int all) => 'оплачено $paid из $all';
  @override String get allPaid => 'Все счета оплачены';
  @override String get newPayment => 'Новая оплата';
  @override String get noBillsTitle => 'Пока нет счетов';
  @override String get noBillsLead => 'Подключите услуги — счета появятся здесь сами';
  @override String get soonHere => 'Раздел в разработке';

  @override String get billsTitle => 'Счета';
  @override String get period => 'Период';
  @override String get dueDate => 'Оплатить до';
  @override String get account => 'Лицевой счёт';
  @override String get object => 'Объект';
  @override String get howCharged => 'Как начислено';
  @override String get requisites => 'Реквизиты платежа';
  @override String get requisitesHint =>
      'Нажмите на строку, чтобы скопировать. ElTolom подставляет реквизиты сам.';
  @override String get payments => 'Платежи по этому счёту';
  @override String get recipient => 'Получатель';
  @override String get inn => 'ИНН';
  @override String get bank => 'Банк';
  @override String get bik => 'БИК';
  @override String get settlementAccount => 'Расчётный счёт';
  @override String get purpose => 'Назначение';
  @override String get copied => 'Скопировано';
  @override String get overdue => 'просрочено';
  @override String dueInDays(int n) =>
      'осталось $n ${plural3(n, 'день', 'дня', 'дней')}';
  @override String get dueToday => 'сегодня последний день';

  @override String get checkoutTitle => 'Оплата счетов';
  @override String get checkoutOne => 'Оплата';
  @override String get whatFor => 'За что платим';
  @override String get payMethod => 'Способ оплаты';
  @override String get walletBalance => 'Баланс';
  @override String get paidTitle => 'Оплачено';
  @override String get paidLead => 'Квитанции сохранены в истории платежей';
  @override String get done => 'Готово';
  @override String get shareReceipts => 'Поделиться квитанциями';
  @override String get paymentsStub =>
      'Платёжный шлюз ещё не подключён: в этой сборке оплата имитируется.';

  @override String get profileTitle => 'Профиль';
  @override String get personal => 'Личные данные';
  @override String get security => 'Безопасность';
  @override String get appSection => 'Приложение';
  @override String get theme => 'Тема';
  @override String get themeSystem => 'Системная';
  @override String get themeLight => 'Светлая';
  @override String get themeDark => 'Тёмная';
  @override String get language => 'Язык';
  @override String get logout => 'Выйти';
  @override String get logoutConfirm => 'Выйти из аккаунта?';
  @override String get version => 'Версия';

  // Платежи, история, отчёты, профиль
  @override String get paymentsTitle => 'Платежи';
  @override String get walletTitle => 'Кошелёк ElTolom';
  @override String get topUp => 'Пополнить';
  @override String get topUpTitle => 'Пополнение кошелька';
  @override String get topUpDone => 'Кошелёк пополнен';
  @override String get newPaymentLead => 'По реквизитам или лицевому счёту';
  @override String get qrPay => 'Оплата по QR';
  @override String get qrPayLead => 'С бумажной квитанции';
  @override String get catalogTitle => 'Куда платить';
  @override String get methodsTitle => 'Способы оплаты';
  @override String get addCard => 'Добавить карту';
  @override String get historyTitle => 'История платежей';
  @override String get historyLead => 'Квитанции и выписки';
  @override String get autopayTitle => 'Автоплатежи';
  @override String get autopayLead => 'Списываем сами 25-го числа';
  @override String get autopayOn => 'Автоплатёж включён';
  @override String get autopayOff => 'Автоплатёж выключен';
  @override String get chooseProvider => 'Выберите получателя';
  @override String get searchHint => 'Поставщик или номер счёта';
  @override String get amountLabel => 'Сумма';
  @override String get checkAccount => 'Проверить';
  @override String get accountError => 'Проверьте номер — такого счёта нет';
  @override String get amountError => 'Введите сумму от 1 до 100 000 сом';
  @override String get confirmTitle => 'Проверьте платёж';
  @override String get qrLead => 'Наведите камеру на QR-код в квитанции';
  @override String get qrDemoBtn => 'Показать пример квитанции';
  @override String get qrFound => 'Квитанция распознана';
  @override String get cameraStub => 'Камера работает в приложении на телефоне. Здесь — пример распознанной квитанции.';
  @override String get historyEmpty => 'Платежей пока нет';
  @override String get receiptTitle => 'Квитанция';
  @override String get receiptNo => 'Номер квитанции';
  @override String get paidAt => 'Когда';
  @override String get methodLabel => 'Способ оплаты';
  @override String get share => 'Поделиться';
  @override String get savePdf => 'Сохранить PDF';
  @override String get repeatPay => 'Повторить платёж';
  @override String get filterAll => 'Все';
  @override String get nothingFound => 'Ничего не нашлось';
  @override String get reportsTitle => 'Отчёты';
  @override String get periodMonth => 'Месяц';
  @override String get periodYear => 'Год';
  @override String get periodPrev => 'Предыдущий период';
  @override String get periodNext => 'Следующий период';
  @override String get spentTotal => 'Потрачено';
  @override String get byCategory => 'По категориям';
  @override String get byObject => 'По объектам';
  @override String get exportCsv => 'Выгрузить CSV';
  @override String get noDataPeriod => 'За этот период платежей не было';
  @override String paymentsCount(int n) =>
      '$n ${plural(n, 'платёж', 'платежа', 'платежей')}';
  @override String get vsPrevMore => 'больше, чем месяцем раньше';
  @override String get vsPrevLess => 'меньше, чем месяцем раньше';
  @override String get personalData => 'Личные данные';
  @override String get personalLead => 'Имя, телефон, почта';
  @override String get objectsTitle => 'Объекты';
  @override String get objectsLead => 'Дом, квартира родителей, дача';
  @override String get accountsTitle => 'Счета и реквизиты';
  @override String get accountsLead => 'Что подключено к ElTolom';
  @override String get addressesTitle => 'Адреса уведомлений';
  @override String get addressesLead => 'Куда присылать об отключениях';
  @override String get familyTitle => 'Семейный доступ';
  @override String get familyLead => 'Кто видит счета и может платить';
  @override String get notifyTitle => 'Уведомления';
  @override String get notifyLead => 'Счета, отключения, тихие часы';
  @override String get securityTitle => 'Безопасность';
  @override String get securityLead => 'Код-пароль, Face ID, устройства';
  @override String get tariffsTitle => 'Тарифы и комиссии';
  @override String get tariffsLead => 'Сколько стоит платёж';
  @override String get supportTitle => 'Поддержка';
  @override String get supportLead => 'Чат и телефон 0 (3222) 5-12-12';
  @override String get deleteAccount => 'Удалить аккаунт';
  @override String get pinTitle => 'Код-пароль';
  @override String get pinLead => 'Спрашивать при входе в приложение';
  @override String get faceId => 'Вход по Face ID';
  @override String get confirmBig => 'Подтверждать платежи от 20 000 сом';
  @override String get devicesTitle => 'Устройства и входы';
  @override String get logoutAll => 'Выйти на всех устройствах';
  @override String get thisDevice => 'Это устройство';
  @override String get notifyBills => 'Счета и сроки оплаты';
  @override String get notifyOutages => 'Отключения воды и света';
  @override String get notifyMarket => 'Афиша и билеты';
  @override String get quietHours => 'Тихие часы 22:00 — 08:00';
  @override String get invite => 'Пригласить';
  @override String get canPay => 'Может платить';
  @override String get canView => 'Только смотрит';
  @override String get removeWord => 'Удалить';
  @override String get editWord => 'Изменить';
  @override String get addWord => 'Добавить';
  @override String get nothingYet => 'Пока пусто';
  @override String get soonWord => 'Скоро';

  // Названия категорий
  @override String catName(String c) => switch (c) {
        'water' => 'Вода',
        'power' => 'Свет',
        'trash' => 'Мусор',
        'gas' => 'Газ',
        'net' => 'Интернет',
        'door' => 'Домофон',
        'mobile' => 'Связь',
        'kid' => 'Садик',
        'school' => 'Школа',
        'course' => 'Курсы',
        'tax' => 'Налоги',
        'market' => 'Билеты',
        _ => 'Другое',
      };

  // Профиль: объекты, счета, семья, безопасность
  @override String get saved => 'Сохранено';
  @override String get nameFull => 'Фамилия и имя';
  @override String get phoneChange => 'Сменить номер';
  @override String get phoneChangeLead => 'Подтвердим новый номер кодом из SMS';
  @override String get objectName => 'Название объекта';
  @override String get objectAddressLabel => 'Адрес объекта';
  @override String get newObject => 'Новый объект';
  @override String get editObject => 'Изменить объект';
  @override String get deleteObjectConfirm => 'Удалить объект вместе с его счетами?';
  @override String get addAccountTitle => 'Добавить счёт';
  @override String get accountNumber => 'Номер лицевого счёта';
  @override String get chooseObject => 'К какому объекту';
  @override String get deleteAccountConfirm => 'Убрать этот счёт из ElTolom?';
  @override String get accountAdded => 'Счёт подключён';
  @override String get addressTitleLabel => 'Название';
  @override String get newAddress => 'Добавить адрес';
  @override String get deleteAddressConfirm => 'Удалить адрес?';
  @override String get inviteMember => 'Пригласить в семью';
  @override String get memberName => 'Имя';
  @override String get memberPhone => 'Телефон';
  @override String get memberRole => 'Кем приходится';
  @override String get memberRights => 'Права';
  @override String get removeMemberConfirm => 'Убрать из семейного доступа?';
  @override String get inviteSent => 'Приглашение отправлено';
  @override String get pinOnMsg => 'Код-пароль включён';
  @override String get pinOffMsg => 'Код-пароль выключен';
  @override String get pinEnter => 'Придумайте код из 4 цифр';
  @override String get pinRepeat => 'Повторите код';
  @override String get pinMismatch => 'Коды не совпали';
  @override String get devicesLead => 'Где вы входили в ElTolom';
  @override String get logoutAllDone => 'Вышли на всех устройствах, кроме этого';
  @override String get revokeDevice => 'Выйти';
  @override String get supportChat => 'Написать в чат';
  @override String get supportCall => 'Позвонить 0 (3222) 5-12-12';
  @override String get supportHours => 'Отвечаем с 8:00 до 20:00, без выходных';
  @override String get deleteAccountLead => 'Аккаунт, счета и история будут удалены. Отменить будет нельзя.';
  @override String get deleteAccountDone => 'Аккаунт удалён';
  @override String get tariffsNote => 'Поставщик платит 0,8% с принятого платежа — это дешевле, чем содержать кассу и бумажные квитанции.';
  @override String get tariffsLead2 => 'Для пользователя переводы бесплатны. ElTolom зарабатывает на комиссии поставщиков и билетах маркета.';
  @override String get offer => 'Публичная оферта';
  @override String get myAccounts => 'Подключённые счета';
  @override String get objectBills => 'счетов на объекте';
  @override List<(String, String, String)> get tariffRows => const [
    ('Коммунальные платежи', 'Вода, свет, мусор, газ, интернет', '0 сом'),
    ('Садик, школа, курсы', 'Оплата по шаблону с реквизитами', '0 сом'),
    ('Налоги и патент', 'Начисления по ИНН', '0 сом'),
    ('Пополнение кошелька', 'С карты любого банка', '0 сом'),
    ('Билеты в маркете', 'Комиссия площадки уже в цене билета', '5%'),
    ('Квитанции и выписки', 'PDF и CSV, без ограничений', '0 сом'),
  ];

  // Счётчики в профиле
  @override String addressCount(int n) => '$n ${plural(n, 'адрес', 'адреса', 'адресов')}';
  @override String membersCount(int n) => '$n ${plural(n, 'участник', 'участника', 'участников')}';
  @override String get sectionAccess => 'Доступ и уведомления';

  // Новая оплата
  @override String get newPaymentHint => 'Реквизиты подставятся сами — вводить их не нужно. Сумму возьмите из квитанции.';

  // Разделы вкладки «Платежи»
  @override String get sectionHistoryAuto => 'История и автоплатежи';

  // Безопасность
  @override String get confirmBigShort => 'Подтверждать крупные платежи';
  @override String get confirmBigLead => 'От 20 000 сом — кодом или Face ID';
  @override String get pinFirst => 'Сначала включите код-пароль';

  // Уведомления и маркет
  @override String get noticesTitle => 'Уведомления';
  @override String get noticesEmpty => 'Пока ничего нового';
  @override String get readAll => 'Отметить прочитанными';
  @override String get marketTitle => 'Маркет и билеты';
  @override String get marketLead => 'Афиша Оша: концерты, кино, спорт';
  @override String get myTickets => 'Мои билеты';
  @override String get ticketsEmpty => 'Билетов пока нет';
  @override String get buyTicket => 'Купить билет';
  @override String get ticketCount => 'Сколько билетов';
  @override String get ticketLess => 'Меньше билетов';
  @override String get ticketMore => 'Больше билетов';
  @override String get ticketBought => 'Билет куплен';
  @override String get showQr => 'Показать QR на входе';
  @override String get ticketUsed => 'Билет использован';
  @override String get ticketReturn => 'Вернуть билет';
  @override String get ticketReturnConfirm => 'Вернуть билет и деньги на кошелёк?';
  @override String get ticketReturned => 'Билет возвращён, деньги на кошельке';
  @override String get eventSoon => 'Скоро';
  @override String get seats => 'мест';
  @override String get priceFrom => 'от';

  // Билеты
  @override String seatsCount(int n) => '$n ${plural(n, 'место', 'места', 'мест')}';
  @override String tr(String ru) => ru;

  // Автоплатёж в карточке счёта
  @override String autopayDay(int day) => 'Автоплатёж $day-го числа';

  @override String daysWord(int n) => plural(n, 'день', 'дня', 'дней');
  @override String shortDueText(DateTime d) => shortDue(d);
  @override String longDateText(DateTime d) => longDate(d);
  @override String monthTitleText(DateTime d) => monthTitle(d);
  @override String dayMonthText(DateTime d) => dayMonth(d);
  @override String periodText(DateTime d) => '${monthName(d.month)} ${d.year}';

  // Главная v4 и новый путь оплаты
  @override String get payWord => 'Оплатить';
  @override String get payAllSum => 'Оплатить всё';
  @override String get dueBy => 'срок';
  @override String get storiesMore => 'листайте вправо';
  @override String storyStep(int i, int n) => '$i из $n';
  @override String get selectedAll => 'Выбраны все';
  @override String get selectNone => 'Снять все';
  @override String selectedOf(int n, int all) => 'Выбрано $n из $all';
  @override String get whatForTitle => 'За что платим';
  @override String get address => 'Адрес';
  @override String get payBy => 'Оплатить до';
  @override String get toPayShort => 'К оплате';
  @override String get payWithTitle => 'Чем оплатить';
  @override String get payWithLead => 'По умолчанию — способ из настроек профиля';
  @override String get mainFromProfile => 'Основной способ из профиля';
  @override String get byRequisites => 'По реквизитам';
  @override String get byRequisitesLead => 'Выберите услугу и введите лицевой счёт';
  @override String get byQrLead => 'Наведите камеру — реквизиты подставятся сами';
  @override String get whatPaying => 'Что оплачиваем';
  @override String get whatPayingLead => 'Выберите услугу — реквизиты поставщика подставим сами';
  @override String get otherRecipient => 'Другой получатель';
  @override String get otherRecipientLead => 'Если услуги нет в списке — по реквизитам вручную';
  @override String get saveAsMine => 'Сохранить как мой счёт';
  @override String saveAsMineLead(String obj) => 'Появится в объекте «$obj» и будет приходить каждый месяц';
  @override String get amountSom => 'Сумма, сом';
  @override String get connectAccount => 'Подключить счёт';
  @override String get connectAccountLead => 'Сохраним реквизиты — счёт будет приходить сам';
  @override String get payOnce => 'Оплатить разово';
  @override String get payOnceLead => 'Без сохранения: ввели счёт и сумму — и готово';
  @override String get allServices => 'Все услуги';

  // Подписи значков услуг
  @override String get svcWater => 'Вода';
  @override String get svcPower => 'Свет';
  @override String get svcTrash => 'Мусор';
  @override String get svcKid => 'Садик';
  @override String get svcSchool => 'Школа';
  @override String get svcNet => 'Интернет';
  @override String get svcGas => 'Газ';
  @override String get svcMobile => 'Связь';
  @override String get svcTax => 'Налоги';

  // Подключение счетов, синхронизация, ошибки и офлайн
  @override String get connectTitle => 'Подключение счёта';
  @override String get connectLead => 'Найдём ваши начисления по лицевому счёту или по адресу';
  @override String get findByAccount => 'По лицевому счёту';
  @override String get findByAccountLead => 'Номер есть на бумажной квитанции';
  @override String get findByAddress => 'По адресу';
  @override String get findByAddressLead => 'Покажем все счета по вашему дому и квартире';
  @override String get searchAccountHint => 'Например, 31-00562';
  @override String get cityLabel2 => 'Город';
  @override String get streetLabel => 'Улица';
  @override String get houseLabel => 'Дом';
  @override String get flatLabel => 'Квартира';
  @override String get searchAction => 'Найти';
  @override String get searching => 'Ищем счета…';
  @override String foundAccounts(int n) => 'Нашли $n ${plural(n, 'счёт', 'счёта', 'счетов')}';
  @override String get foundNothing => 'По этим данным счетов не нашлось';
  @override String get foundNothingLead => 'Проверьте номер или адрес. Если счёта нет в системе — добавьте его вручную по реквизитам.';
  @override String get alreadyConnected => 'Уже подключён';
  @override String get connectSelected => 'Подключить выбранные';
  @override String get connectOne => 'Подключить счёт';
  @override String get accountHolder => 'Владелец счёта';
  @override String get lastCharge => 'Последнее начисление';
  @override String get noCharges => 'Начислений пока нет';
  @override String get checkingAccount => 'Проверяем счёт…';
  @override String get confirmOwnership => 'Подтвердите, что счёт ваш';
  @override String get confirmOwnershipLead => 'Введите последние четыре цифры суммы из прошлой квитанции или код из SMS';
  @override String get connectedOk => 'Счёт подключён';
  @override String connectedCount(int n) => 'Подключили $n ${plural(n, 'счёт', 'счёта', 'счетов')}';
  @override String get disconnectAccount => 'Отключить счёт';
  @override String get disconnectConfirm => 'Отключить счёт от ElTolom? История платежей останется.';
  @override String get disconnected => 'Счёт отключён';
  @override String get syncOk => 'Начисления актуальны';
  @override String get syncPending => 'Обновляем начисления…';
  @override String get syncFailed => 'Не удалось обновить';
  @override String syncedAt(String when) => 'Обновлено $when';
  @override String get refreshAction => 'Обновить';
  @override String get pullToRefresh => 'Потяните вниз, чтобы обновить';
  @override String get errorTitle => 'Что-то пошло не так';
  @override String get errorNetwork => 'Нет связи с сервером';
  @override String get errorNetworkLead => 'Проверьте интернет и попробуйте ещё раз. Данные ниже — из последней загрузки.';
  @override String get errorServer => 'Сервер не ответил';
  @override String get errorNotFound => 'Ничего не найдено';
  @override String get errorValidation => 'Проверьте введённые данные';
  @override String get errorAuth => 'Нужно войти заново';
  @override String get errorUnknown => 'Неизвестная ошибка';
  @override String get retryAction => 'Повторить';
  @override String get offlineBanner => 'Нет сети — показываем сохранённые данные';
  @override String get offlineQueued => 'Отправим, когда появится сеть';
  @override String get loadingData => 'Загружаем…';

  // Подключение счёта: итоги
  @override String get chargedTotal => 'Начислено по выбранным';
  @override String get connectAnother => 'Подключить ещё счёт';
  @override String get backToAccounts => 'К моим счетам';

  // Демо-раздел профиля
  @override String get demoSection => 'Для демонстрации';
  @override String get demoOffline => 'Режим без сети';
  @override String get demoOfflineLead => 'Показать, как приложение работает офлайн';
  @override String get demoDataSource => 'Источник данных';
  @override String get demoDataMock => 'Встроенный демо-реестр';

  // Подключение счетов: предпросмотр, перенос, ошибки и пустые экраны
  @override String connectedPartly(int n, int all) => 'Подключено $n из $all';
  @override String get connectPartlyLead => 'Остальные не удалось подключить — посмотрите причину и повторите';
  @override String connectFailedFor(String title) => 'Не удалось: $title';
  @override String get previewAction => 'Посмотреть начисления';
  @override String get previewTitle => 'Что будет приходить';
  @override String get previewLead => 'Эти начисления появятся в приложении после подключения';
  @override String get accountNoInvalid => 'Проверьте номер лицевого счёта';
  @override String accountNoFormat(String hint) => 'Формат: $hint';
  @override String get accountClosed => 'Счёт закрыт у поставщика';
  @override String get noObjectsTitle => 'Сначала добавьте объект';
  @override String get noObjectsLead => 'Счёт подключается к объекту — дому, квартире или офису';
  @override String get createObjectAction => 'Создать объект';
  @override String get providerSearchHint => 'Название или услуга';
  @override String get pendingConnect => 'Подключим, когда появится сеть';
  @override String get pendingDisconnect => 'Отключим, когда появится сеть';
  @override String get moveToObject => 'Перенести на другой объект';
  @override String get movedOk => 'Счёт перенесён';
  @override String disconnectUnpaid(String sum) => 'По счёту осталось $sum сом неоплаченных начислений';
  @override String get disconnectLastForObject => 'Это последний счёт объекта — после отключения он останется пустым';
  @override String get syncHint => 'Начисления давно не обновлялись';
  @override String get retryOnlyFailed => 'Повторить для неудачных';
  @override String get pageNotFound => 'Страница не найдена';
  @override String get pageNotFoundLead => 'Похоже, ссылка устарела. Вернитесь на главную';
  @override String get payPending => 'Платёж принят, подтверждаем';
  @override String get walletNotEnough => 'На кошельке недостаточно средств';

  // Блокировка, биометрия, QR камерой
  @override String get lockTitle => 'Введите код-пароль';
  @override String lockWrong(int left) => 'Неверный код. Осталось попыток: $left';
  @override String get lockForgot => 'Забыли код? Войти заново';
  @override String get lockForgotLead => 'Код сбросится, а войти нужно будет заново по номеру телефона.';
  @override String get lockedOut => 'Код введён неверно 5 раз — войдите заново';
  @override String get bioUnlockReason => 'Войти в ElTolom';
  @override String get bioUnlockBtn => 'Face ID или отпечаток';
  @override String bioPayReason(String sum) => 'Подтвердите платёж на $sum сом';
  @override String get payConfirmPin => 'Введите код-пароль, чтобы оплатить';
  @override String get bioUnavailable => 'На телефоне не настроены Face ID или отпечаток';
  @override String get bioOnMsg => 'Вход по Face ID или отпечатку включён';
  @override String get faceIdLead => 'Вместо кода при входе и оплате';
  @override String get cameraDenied => 'Нет доступа к камере. Разрешите его в настройках телефона.';
  @override String get cameraNone => 'Камера на этом устройстве недоступна';
  @override String get qrNotReceipt => 'Это не QR-код квитанции';
  @override String get qrUnknownProvider => 'Квитанция службы, которой пока нет в ElTolom';
  @override String get qrBadAccount => 'Лицевой счёт в QR не подходит службе — проверьте квитанцию';
  @override String get qrTorch => 'Фонарик';

  // Обновления приложения
  @override String get updateForceTitle => 'Обновите ElTolom';
  @override String get updateForceLead => 'Эта версия больше не поддерживается: платежи в ней могут не пройти. Обновление займёт минуту, счета и история сохранятся.';
  @override String get updateNow => 'Обновить';
  @override String get updateLater => 'Позже';
  @override String updateSoftTitle(String v) => 'Доступна версия $v';
  @override String whatsNewTitle(String v) => 'Что нового в версии $v';
  @override String get whatsNewOk => 'Понятно';
  @override String get updateNoStore => 'Откройте Google Play или App Store и обновите ElTolom';

  // Оплата через банк
  @override String get payTest => 'Тестовый платёж, деньги не спишутся';
  @override String get payTestChip => 'Тестовый платёж';
  @override String get payTestDone => 'Это был тестовый платёж: деньги не списаны';
  @override String get payConfirmed => 'Банк подтвердил оплату, деньги идут службе';
  @override String get payDirect => 'Деньги идут сразу службе через приложение вашего банка';
  @override String get paySeparate => 'Каждая служба получает деньги на свой счёт, поэтому платежи раздельные';
  @override String get payNotReady => 'Эта служба пока не принимает оплату в приложении';
  @override String get payStarted => 'Платёж уже начат, второй не нужен';
  @override String get payOpen => 'Открыть платёж';
  @override String get paysOpenTitle => 'Незаконченные платежи';
  @override String get payService => 'Служба';
  @override String get payViaBank => 'Через приложение банка';
  @override String payUntil(String time) => 'Оплатите до $time';
  @override String get payPreparing => 'Банк готовит оплату, подождите несколько секунд';
  @override String get payWaiting => 'Ждём подтверждения банка';
  @override String get payWaitingLead => 'Экран можно закрыть: квитанция появится в истории платежей';
  @override String get payPickBank => 'Выберите свой банк';
  @override String get payOpenPage => 'Открыть страницу оплаты';
  @override String get payQrLead => 'Чтобы оплатить с другого телефона, отсканируйте этот QR';
  @override String get payLinkFail => 'Не получилось открыть. Попробуйте оплатить по QR';
  @override String get payNoLink => 'Нет связи, проверим снова';
  @override String get payChecking => 'Деньги пришли, служба проверит платёж';
  @override String get payCheckingLead => 'Сумма или время оплаты не совпали с платежом. Второй раз не платите: позвоните в службу и назовите номер квитанции.';
  @override String get payExpired => 'Срок оплаты вышел';
  @override String get payExpiredLead => 'Банк пока не подтвердил оплату. Если вы уже заплатили, подождите: подтверждение может прийти позже. Если нет, попробуйте ещё раз.';
  @override String get payFailed => 'Платёж не получился';
  @override String get payFailedLead => 'Банк не подтвердил оплату. Если деньги всё-таки списались, сначала спросите свой банк и только потом платите ещё раз.';
  @override String get payRefunded => 'Служба вернула деньги';
  @override String get payRefundedLead => 'Этот платёж не засчитан. Если счёт ещё не оплачен, заплатите снова.';
  @override String get payAlready => 'Уже оплачено';
  @override String get payAlreadyLead => 'Деньги за это уже пришли, второй раз не платите. Квитанция – в истории платежей.';
  @override String get payAgain => 'Попробовать ещё раз';
  @override String get payTooOften => 'Слишком много попыток. Подождите несколько минут';
  @override String payOtherAmount(String sum) => 'Служба ждёт другую сумму: $sum сом. Проверьте и нажмите ещё раз';
  @override String get payNoBill => 'По этому номеру служба не нашла начислений. Проверьте номер';
  @override String get payOldAmount => 'Этот счёт уже оплачивают с другого телефона по старой сумме. Попробуйте через полчаса';
  @override String get payRefundedChip => 'Деньги вернули';
  @override String get payRefundedBill => 'Служба вернула деньги за этот счёт, он снова не оплачен';
  @override String get payTicketsOff => 'Билеты пока нельзя оплатить в приложении';
  @override String get autopayNone => 'Автоплатежа пока нет';
  @override String get autopayNoneLead => 'Каждый счёт вы оплачиваете сами в приложении своего банка';
}

class SKy implements S {
  const SKy();
  @override String get langName => 'Кыргызча';
  @override String get appName => 'ElTolom';
  @override String get byElbagar => 'ELBAGAR продуктусу';
  @override String get cont => 'Улантуу';
  @override String get cancel => 'Жокко чыгаруу';
  @override String get save => 'Сактоо';
  @override String get ready => 'Даяр';
  @override String get back => 'Артка';
  @override String get close => 'Жабуу';
  @override String get details => 'Чоо-жайы';
  @override String get pay => 'Төлөө';
  @override String get payAll => 'Баарын төлөө';
  @override String get selected => 'Тандалды';
  @override String get selectAll => 'Баарын тандоо';
  @override String get unselectAll => 'Баарын алып салуу';
  @override String get total => 'Жыйынтык';
  @override String get som => 'сом';
  @override String get skip => 'Өткөрүп жиберүү';

  @override String get welcomeTitle => 'Үйдүн бардык төлөмдөрү\u00A0— бир\u00A0тиркемеде';
  @override String get welcomeLead =>
      'Коммуналка, бала бакча жана мектеп — квитанциясыз жана реквизитсиз. Ал эми суу менен жарыктын өчүрүлүшүн алдын ала билесиз.';
  @override String get welcomeCity => 'Ош шаарында иштейбиз · жакында башка шаарларда';
  @override String get start => 'Баштоо';
  @override String get haveAccount => 'Менде аккаунт бар';
  @override String get loginTitle => 'ElTolom кирүү';
  @override String get loginLead => 'Ыңгайлуу ыкманы тандаңыз — код бир нече секундда келет.';
  @override String get byPhone => 'Телефон';
  @override String get byEmail => 'Почта';
  @override String get byTelegram => 'Telegram';
  @override String get phoneLabel => 'Телефон номери';
  @override String get phoneHint => '555 12 34 56';
  @override String get emailLabel => 'Электрондук почта';
  @override String get emailHint => 'name@example.com';
  @override String get getCode => 'Код алуу';
  @override String get telegramLead =>
      '@eltolom_bot ботун ачып, «Кирүү» баскычын басыңыз. Код чатка келет — кийинки кадамда киргизиңиз.';
  @override String get openTelegram => 'Telegram ачуу';
  @override String get telegramWait => 'Telegramдан ырастоону күтүп жатабыз…';
  @override String get telegramDone => 'Telegram кирүүнү ырастады';
  @override String get phoneError => '+996 дан кийин 9 сан керек';
  @override String get emailError => 'Дарегиңизди текшериңиз — мисалы, name@example.com';
  @override String get agreement =>
      'Улантуу менен сиз оферта жана купуялык саясаты менен макул болосуз';

  @override String get otpTitle => 'Кодду киргизиңиз';
  @override String otpSentPhone(String to) => '$to номерине SMS жөнөттүк';
  @override String otpSentEmail(String to) => '$to дарегине кат жөнөттүк';
  @override String get otpChange => 'Өзгөртүү';
  @override String get otpDemo => 'Демодогу код: 4815';
  @override String get otpPaste => 'Коюу';
  @override String otpResendIn(String time) => '$time кийин кайра жөнөтүү';
  @override String get otpResend => 'Кодду кайра жөнөтүү';
  @override String get otpChecking => 'Кодду текшерип жатабыз…';
  @override String get otpWrong => 'Код туура эмес. Демодо бул 4815';
  @override String get otpWrongReal => 'Код туура эмес';
  @override String get otpOld => 'Коддун мөөнөтү бүттү. Жаңысын сураңыз';
  @override String otpWait(int minutes) => 'Өтө тез-тез. $minutes мүнөттөн кийин аракет кылыңыз';
  @override String get otpNotSent => 'Код жөнөтүлгөн жок. Кийинчерээк аракет кылыңыз';
  @override String get contactTaken => 'Бул номер башка профилде бар';
  @override String get loginClosed => 'Кирүү убактылуу жабык. Кийинчерээк аракет кылыңыз';
  @override String get nameError => 'Атыңызды жазыңыз';
  @override String get otpOk => 'Код ырасталды';

  @override String get setupTitle => 'Таанышып алалы';
  @override String get setupLead =>
      'Дарек эсептерди тартып алуу жана өчүрүүлөр тууралуу эскертүү үчүн керек.';
  @override String get nameLabel => 'Аты-жөнү';
  @override String get nameHint => 'Токтогулова Айгерим';
  @override String get addressLabel => 'Көчө, үй, батир';
  @override String get addressHint => 'Курманжан Датка көч., 212, 14-батир';
  @override String get cityLabel => 'Шаар';
  @override String get finish => 'Даяр, ElTolom ачуу';

  @override String get tabHome => 'Башкы';
  @override String get tabPayments => 'Төлөмдөр';
  @override String get tabReports => 'Отчёттор';
  @override String get tabProfile => 'Профиль';

  @override String hello(String name) => 'Салам, $name';
  @override String get toPay => 'Төлөөгө';
  @override String get billsWord => 'Эсептер';
  @override String billsCount(int n) => '$n эсеп';
  @override String paidOf(int paid, int all) => '$all эсептен $paid төлөндү';
  @override String get allPaid => 'Бардык эсептер төлөндү';
  @override String get newPayment => 'Жаңы төлөм';
  @override String get noBillsTitle => 'Азырынча эсеп жок';
  @override String get noBillsLead => 'Кызматтарды туташтырыңыз — эсептер өзү пайда болот';
  @override String get soonHere => 'Бөлүм иштелип жатат';

  @override String get billsTitle => 'Эсептер';
  @override String get period => 'Мезгил';
  @override String get dueDate => 'Төлөө мөөнөтү';
  @override String get account => 'Жеке эсеп';
  @override String get object => 'Объект';
  @override String get howCharged => 'Кантип эсептелди';
  @override String get requisites => 'Төлөмдүн реквизиттери';
  @override String get requisitesHint =>
      'Көчүрүү үчүн сапты басыңыз. ElTolom реквизиттерди өзү коёт.';
  @override String get payments => 'Бул эсеп боюнча төлөмдөр';
  @override String get recipient => 'Алуучу';
  @override String get inn => 'ИНН';
  @override String get bank => 'Банк';
  @override String get bik => 'БИК';
  @override String get settlementAccount => 'Эсептешүү эсеби';
  @override String get purpose => 'Багыты';
  @override String get copied => 'Көчүрүлдү';
  @override String get overdue => 'мөөнөтү өттү';
  @override String dueInDays(int n) => '$n күн калды';
  @override String get dueToday => 'бүгүн акыркы күн';

  @override String get checkoutTitle => 'Эсептерди төлөө';
  @override String get checkoutOne => 'Төлөм';
  @override String get whatFor => 'Эмне үчүн төлөйбүз';
  @override String get payMethod => 'Төлөм ыкмасы';
  @override String get walletBalance => 'Баланс';
  @override String get paidTitle => 'Төлөндү';
  @override String get paidLead => 'Квитанциялар төлөм тарыхында сакталды';
  @override String get done => 'Даяр';
  @override String get shareReceipts => 'Квитанциялар менен бөлүшүү';
  @override String get paymentsStub =>
      'Төлөм шлюзу азырынча туташтырылган жок: бул курулушта төлөм имитацияланат.';

  @override String get profileTitle => 'Профиль';
  @override String get personal => 'Жеке маалымат';
  @override String get security => 'Коопсуздук';
  @override String get appSection => 'Тиркеме';
  @override String get theme => 'Тема';
  @override String get themeSystem => 'Системалык';
  @override String get themeLight => 'Жарык';
  @override String get themeDark => 'Караңгы';
  @override String get language => 'Тил';
  @override String get logout => 'Чыгуу';
  @override String get logoutConfirm => 'Аккаунттан чыгасызбы?';
  @override String get version => 'Версия';

  // Платежи, история, отчёты, профиль
  @override String get paymentsTitle => 'Төлөмдөр';
  @override String get walletTitle => 'ElTolom капчыгы';
  @override String get topUp => 'Толуктоо';
  @override String get topUpTitle => 'Капчыкты толуктоо';
  @override String get topUpDone => 'Капчык толукталды';
  @override String get newPaymentLead => 'Реквизиттер же жеке эсеп боюнча';
  @override String get qrPay => 'QR аркылуу төлөм';
  @override String get qrPayLead => 'Кагаз квитанциядан';
  @override String get catalogTitle => 'Кайда төлөө';
  @override String get methodsTitle => 'Төлөм ыкмалары';
  @override String get addCard => 'Карта кошуу';
  @override String get historyTitle => 'Төлөмдөр тарыхы';
  @override String get historyLead => 'Квитанциялар жана көчүрмөлөр';
  @override String get autopayTitle => 'Автотөлөмдөр';
  @override String get autopayLead => 'Ар айдын 25инде өзүбүз алабыз';
  @override String get autopayOn => 'Автотөлөм күйгүзүлдү';
  @override String get autopayOff => 'Автотөлөм өчүрүлдү';
  @override String get chooseProvider => 'Алуучуну тандаңыз';
  @override String get searchHint => 'Камсыздоочу же эсеп номери';
  @override String get amountLabel => 'Сумма';
  @override String get checkAccount => 'Текшерүү';
  @override String get accountError => 'Номерди текшериңиз — мындай эсеп жок';
  @override String get amountError => '1ден 100 000 сомго чейин сумманы жазыңыз';
  @override String get confirmTitle => 'Төлөмдү текшериңиз';
  @override String get qrLead => 'Камераны квитанциядагы QR-кодго багыттаңыз';
  @override String get qrDemoBtn => 'Квитанциянын үлгүсүн көрсөтүү';
  @override String get qrFound => 'Квитанция таанылды';
  @override String get cameraStub => 'Камера телефондогу колдонмодо иштейт. Бул жерде — таанылган квитанциянын үлгүсү.';
  @override String get historyEmpty => 'Азырынча төлөмдөр жок';
  @override String get receiptTitle => 'Квитанция';
  @override String get receiptNo => 'Квитанция номери';
  @override String get paidAt => 'Качан';
  @override String get methodLabel => 'Төлөм ыкмасы';
  @override String get share => 'Бөлүшүү';
  @override String get savePdf => 'PDF сактоо';
  @override String get repeatPay => 'Төлөмдү кайталоо';
  @override String get filterAll => 'Баары';
  @override String get nothingFound => 'Эч нерсе табылган жок';
  @override String get reportsTitle => 'Отчёттор';
  @override String get periodMonth => 'Ай';
  @override String get periodYear => 'Жыл';
  @override String get periodPrev => 'Мурунку мезгил';
  @override String get periodNext => 'Кийинки мезгил';
  @override String get spentTotal => 'Сарпталды';
  @override String get byCategory => 'Категориялар боюнча';
  @override String get byObject => 'Объекттер боюнча';
  @override String get exportCsv => 'CSV жүктөө';
  @override String get noDataPeriod => 'Бул мезгилде төлөмдөр болгон жок';
  @override String paymentsCount(int n) => '$n төлөм';
  @override String get vsPrevMore => 'бир ай мурункуга караганда көп';
  @override String get vsPrevLess => 'бир ай мурункуга караганда аз';
  @override String get personalData => 'Жеке маалыматтар';
  @override String get personalLead => 'Аты, телефон, почта';
  @override String get objectsTitle => 'Объекттер';
  @override String get objectsLead => 'Үй, ата-энелердин батири, дача';
  @override String get accountsTitle => 'Эсептер жана реквизиттер';
  @override String get accountsLead => 'ElTolomгө эмне туташтырылган';
  @override String get addressesTitle => 'Билдирүү даректери';
  @override String get addressesLead => 'Өчүрүлүүлөр жөнүндө кайда жиберүү';
  @override String get familyTitle => 'Үй-бүлөлүк мүмкүнчүлүк';
  @override String get familyLead => 'Ким эсептерди көрөт жана төлөй алат';
  @override String get notifyTitle => 'Билдирүүлөр';
  @override String get notifyLead => 'Эсептер, өчүрүлүүлөр, тынч саат';
  @override String get securityTitle => 'Коопсуздук';
  @override String get securityLead => 'Код-сырсөз, Face ID, түзмөктөр';
  @override String get tariffsTitle => 'Тарифтер жана комиссиялар';
  @override String get tariffsLead => 'Төлөм канча турат';
  @override String get supportTitle => 'Колдоо';
  @override String get supportLead => 'Чат жана телефон 0 (3222) 5-12-12';
  @override String get deleteAccount => 'Аккаунтту өчүрүү';
  @override String get pinTitle => 'Код-сырсөз';
  @override String get pinLead => 'Колдонмого киргенде суроо';
  @override String get faceId => 'Face ID менен кирүү';
  @override String get confirmBig => '20 000 сомдон жогорку төлөмдөрдү ырастоо';
  @override String get devicesTitle => 'Түзмөктөр жана кирүүлөр';
  @override String get logoutAll => 'Бардык түзмөктөрдөн чыгуу';
  @override String get thisDevice => 'Ушул түзмөк';
  @override String get notifyBills => 'Эсептер жана төлөм мөөнөттөрү';
  @override String get notifyOutages => 'Суу жана жарык өчүрүлүүлөрү';
  @override String get notifyMarket => 'Афиша жана билеттер';
  @override String get quietHours => 'Тынч саат 22:00 — 08:00';
  @override String get invite => 'Чакыруу';
  @override String get canPay => 'Төлөй алат';
  @override String get canView => 'Көрө гана алат';
  @override String get removeWord => 'Өчүрүү';
  @override String get editWord => 'Өзгөртүү';
  @override String get addWord => 'Кошуу';
  @override String get nothingYet => 'Азырынча бош';
  @override String get soonWord => 'Жакында';

  // Названия категорий
  @override String catName(String c) => switch (c) {
        'water' => 'Суу',
        'power' => 'Жарык',
        'trash' => 'Таштанды',
        'gas' => 'Газ',
        'net' => 'Интернет',
        'door' => 'Домофон',
        'mobile' => 'Байланыш',
        'kid' => 'Бакча',
        'school' => 'Мектеп',
        'course' => 'Курстар',
        'tax' => 'Салыктар',
        'market' => 'Билеттер',
        _ => 'Башка',
      };

  // Профиль: объекты, счета, семья, безопасность
  @override String get saved => 'Сакталды';
  @override String get nameFull => 'Аты-жөнү';
  @override String get phoneChange => 'Номерди өзгөртүү';
  @override String get phoneChangeLead => 'Жаңы номерди SMS коду менен ырастайбыз';
  @override String get objectName => 'Объекттин аталышы';
  @override String get objectAddressLabel => 'Объекттин дареги';
  @override String get newObject => 'Жаңы объект';
  @override String get editObject => 'Объектти өзгөртүү';
  @override String get deleteObjectConfirm => 'Объектти эсептери менен өчүрөсүзбү?';
  @override String get addAccountTitle => 'Эсеп кошуу';
  @override String get accountNumber => 'Жеке эсеп номери';
  @override String get chooseObject => 'Кайсы объектке';
  @override String get deleteAccountConfirm => 'Бул эсепти ElTolomдөн алып салабызбы?';
  @override String get accountAdded => 'Эсеп туташтырылды';
  @override String get addressTitleLabel => 'Аталышы';
  @override String get newAddress => 'Дарек кошуу';
  @override String get deleteAddressConfirm => 'Даректи өчүрөбүзбү?';
  @override String get inviteMember => 'Үй-бүлөгө чакыруу';
  @override String get memberName => 'Аты';
  @override String get memberPhone => 'Телефон';
  @override String get memberRole => 'Ким болот';
  @override String get memberRights => 'Укуктар';
  @override String get removeMemberConfirm => 'Үй-бүлөлүк мүмкүнчүлүктөн алып салабызбы?';
  @override String get inviteSent => 'Чакыруу жөнөтүлдү';
  @override String get pinOnMsg => 'Код-сырсөз күйгүзүлдү';
  @override String get pinOffMsg => 'Код-сырсөз өчүрүлдү';
  @override String get pinEnter => '4 сандан турган код ойлоп табыңыз';
  @override String get pinRepeat => 'Кодду кайталаңыз';
  @override String get pinMismatch => 'Коддор дал келген жок';
  @override String get devicesLead => 'ElTolomгө кайдан киргенсиз';
  @override String get logoutAllDone => 'Ушул түзмөктөн башка баарынан чыктык';
  @override String get revokeDevice => 'Чыгуу';
  @override String get supportChat => 'Чатка жазуу';
  @override String get supportCall => '0 (3222) 5-12-12 чалуу';
  @override String get supportHours => '8:00дөн 20:00гө чейин, дем алышсыз жооп беребиз';
  @override String get deleteAccountLead => 'Аккаунт, эсептер жана тарых өчүрүлөт. Кайтарууга болбойт.';
  @override String get deleteAccountDone => 'Аккаунт өчүрүлдү';
  @override String get tariffsNote => 'Камсыздоочу кабыл алынган төлөмдөн 0,8% төлөйт — бул касса менен кагаз квитанцияларды кармагандан арзан.';
  @override String get tariffsLead2 => 'Колдонуучу үчүн которуулар акысыз. ElTolom камсыздоочулардын комиссиясынан жана маркет билеттеринен киреше алат.';
  @override String get offer => 'Ачык оферта';
  @override String get myAccounts => 'Туташтырылган эсептер';
  @override String get objectBills => 'объекттеги эсептер';
  @override List<(String, String, String)> get tariffRows => const [
    ('Коммуналдык төлөмдөр', 'Суу, жарык, таштанды, газ, интернет', '0 сом'),
    ('Бала бакча, мектеп, курстар', 'Реквизиттери бар шаблон боюнча төлөм', '0 сом'),
    ('Салыктар жана патент', 'ИНН боюнча эсептөөлөр', '0 сом'),
    ('Капчыкты толуктоо', 'Каалаган банктын картасынан', '0 сом'),
    ('Маркеттеги билеттер', 'Аянтчанын комиссиясы билеттин баасына кирген', '5%'),
    ('Квитанциялар жана көчүрмөлөр', 'PDF жана CSV, чектөөсүз', '0 сом'),
  ];

  // Счётчики в профиле
  @override String addressCount(int n) => '$n дарек';
  @override String membersCount(int n) => '$n катышуучу';
  @override String get sectionAccess => 'Мүмкүнчүлүк жана билдирүүлөр';

  // Новая оплата
  @override String get newPaymentHint => 'Реквизиттер өзү коюлат — аларды жазуунун кереги жок. Сумманы квитанциядан алыңыз.';

  // Разделы вкладки «Платежи»
  @override String get sectionHistoryAuto => 'Тарых жана автотөлөмдөр';

  // Безопасность
  @override String get confirmBigShort => 'Ири төлөмдөрдү ырастоо';
  @override String get confirmBigLead => '20 000 сомдон жогору — код же Face ID менен';
  @override String get pinFirst => 'Адегенде код-сырсөздү күйгүзүңүз';

  // Уведомления и маркет
  @override String get noticesTitle => 'Билдирүүлөр';
  @override String get noticesEmpty => 'Азырынча жаңылык жок';
  @override String get readAll => 'Окулду деп белгилөө';
  @override String get marketTitle => 'Маркет жана билеттер';
  @override String get marketLead => 'Оштун афишасы: концерттер, кино, спорт';
  @override String get myTickets => 'Менин билеттерим';
  @override String get ticketsEmpty => 'Азырынча билет жок';
  @override String get buyTicket => 'Билет сатып алуу';
  @override String get ticketCount => 'Канча билет';
  @override String get ticketLess => 'Билетти азайтуу';
  @override String get ticketMore => 'Билетти көбөйтүү';
  @override String get ticketBought => 'Билет сатып алынды';
  @override String get showQr => 'Кирүүдө QR көрсөтүү';
  @override String get ticketUsed => 'Билет колдонулду';
  @override String get ticketReturn => 'Билетти кайтаруу';
  @override String get ticketReturnConfirm => 'Билетти кайтарып, акчаны капчыкка саламбы?';
  @override String get ticketReturned => 'Билет кайтарылды, акча капчыкта';
  @override String get eventSoon => 'Жакында';
  @override String get seats => 'орун';
  @override String get priceFrom => 'баштап';

  // Билеты
  @override String seatsCount(int n) => '$n орун';
  @override String tr(String ru) => _kyData[ru] ?? ru;

  // Автоплатёж в карточке счёта
  @override String autopayDay(int day) => 'Ар айдын $dayинде автотөлөм';

  @override String daysWord(int n) => 'күн';
  @override String shortDueText(DateTime d) => '${d.day}-${_kyShort[d.month - 1]} чейин';
  @override String longDateText(DateTime d) => '${d.day}-${_kyMonths[d.month - 1]} ${d.year}';
  @override String monthTitleText(DateTime d) {
    final n = _kyMonths[d.month - 1];
    return '${n[0].toUpperCase()}${n.substring(1)} ${d.year}';
  }
  @override String dayMonthText(DateTime d) => '${d.day}-${_kyShort[d.month - 1]}';
  @override String periodText(DateTime d) => '${_kyMonths[d.month - 1]} ${d.year}';

  // Главная v4 и новый путь оплаты
  @override String get payWord => 'Төлөө';
  @override String get payAllSum => 'Баарын төлөө';
  @override String get dueBy => 'мөөнөт';
  @override String get storiesMore => 'оңго жылдырыңыз';
  @override String storyStep(int i, int n) => '$n ичинен $i';
  @override String get selectedAll => 'Баары тандалды';
  @override String get selectNone => 'Баарын алып салуу';
  @override String selectedOf(int n, int all) => '$allдан $n тандалды';
  @override String get whatForTitle => 'Эмне үчүн төлөйбүз';
  @override String get address => 'Дарек';
  @override String get payBy => 'Төлөө мөөнөтү';
  @override String get toPayShort => 'Төлөөгө';
  @override String get payWithTitle => 'Эмне менен төлөйбүз';
  @override String get payWithLead => 'Демейки — профилдеги ыкма';
  @override String get mainFromProfile => 'Профилдеги негизги ыкма';
  @override String get byRequisites => 'Реквизиттер боюнча';
  @override String get byRequisitesLead => 'Кызматты тандап, жеке эсепти жазыңыз';
  @override String get byQrLead => 'Камераны багыттаңыз — реквизиттер өзү коюлат';
  @override String get whatPaying => 'Эмне төлөйбүз';
  @override String get whatPayingLead => 'Кызматты тандаңыз — камсыздоочунун реквизиттерин өзүбүз коёбуз';
  @override String get otherRecipient => 'Башка алуучу';
  @override String get otherRecipientLead => 'Тизмеде кызмат жок болсо — реквизиттерди колго жазыңыз';
  @override String get saveAsMine => 'Менин эсебим катары сактоо';
  @override String saveAsMineLead(String obj) => '«$obj» объектинде пайда болуп, ар ай сайын келип турат';
  @override String get amountSom => 'Сумма, сом';
  @override String get connectAccount => 'Эсепти туташтыруу';
  @override String get connectAccountLead => 'Реквизиттерди сактайбыз — эсеп өзү келип турат';
  @override String get payOnce => 'Бир жолу төлөө';
  @override String get payOnceLead => 'Сактабастан: эсеп менен сумманы жазып — бүттү';
  @override String get allServices => 'Бардык кызматтар';

  // Подписи значков услуг
  @override String get svcWater => 'Суу';
  @override String get svcPower => 'Жарык';
  @override String get svcTrash => 'Таштанды';
  @override String get svcKid => 'Бакча';
  @override String get svcSchool => 'Мектеп';
  @override String get svcNet => 'Интернет';
  @override String get svcGas => 'Газ';
  @override String get svcMobile => 'Байланыш';
  @override String get svcTax => 'Салыктар';

  // Подключение счетов, синхронизация, ошибки и офлайн
  @override String get connectTitle => 'Эсепти туташтыруу';
  @override String get connectLead => 'Жеке эсеп же дарек боюнча эсептөөлөрүңүздү табабыз';
  @override String get findByAccount => 'Жеке эсеп боюнча';
  @override String get findByAccountLead => 'Номер кагаз квитанцияда бар';
  @override String get findByAddress => 'Дарек боюнча';
  @override String get findByAddressLead => 'Үйүңүз жана батириңиз боюнча бардык эсептерди көрсөтөбүз';
  @override String get searchAccountHint => 'Мисалы, 31-00562';
  @override String get cityLabel2 => 'Шаар';
  @override String get streetLabel => 'Көчө';
  @override String get houseLabel => 'Үй';
  @override String get flatLabel => 'Батир';
  @override String get searchAction => 'Табуу';
  @override String get searching => 'Эсептерди издеп жатабыз…';
  @override String foundAccounts(int n) => '$n эсеп табылды';
  @override String get foundNothing => 'Бул маалыматтар боюнча эсеп табылган жок';
  @override String get foundNothingLead => 'Номерди же даректи текшериңиз. Системада эсеп жок болсо — реквизиттер боюнча кол менен кошуңуз.';
  @override String get alreadyConnected => 'Мурунтан туташкан';
  @override String get connectSelected => 'Тандалгандарды туташтыруу';
  @override String get connectOne => 'Эсепти туташтыруу';
  @override String get accountHolder => 'Эсептин ээси';
  @override String get lastCharge => 'Акыркы эсептөө';
  @override String get noCharges => 'Азырынча эсептөө жок';
  @override String get checkingAccount => 'Эсепти текшерип жатабыз…';
  @override String get confirmOwnership => 'Эсеп сиздики экенин ырастаңыз';
  @override String get confirmOwnershipLead => 'Өткөн квитанциядагы сумманын акыркы төрт санын же SMS кодун жазыңыз';
  @override String get connectedOk => 'Эсеп туташтырылды';
  @override String connectedCount(int n) => '$n эсеп туташтырылды';
  @override String get disconnectAccount => 'Эсепти ажыратуу';
  @override String get disconnectConfirm => 'Эсепти ElTolomдөн ажыратабызбы? Төлөмдөр тарыхы калат.';
  @override String get disconnected => 'Эсеп ажыратылды';
  @override String get syncOk => 'Эсептөөлөр жаңы';
  @override String get syncPending => 'Эсептөөлөрдү жаңылап жатабыз…';
  @override String get syncFailed => 'Жаңылоо ишке ашкан жок';
  @override String syncedAt(String when) => '$when жаңыланды';
  @override String get refreshAction => 'Жаңылоо';
  @override String get pullToRefresh => 'Жаңылоо үчүн ылдый тартыңыз';
  @override String get errorTitle => 'Бир нерсе туура эмес кетти';
  @override String get errorNetwork => 'Сервер менен байланыш жок';
  @override String get errorNetworkLead => 'Интернетти текшерип, кайра аракет кылыңыз. Төмөндөгү маалыматтар — акыркы жүктөөдөн.';
  @override String get errorServer => 'Сервер жооп берген жок';
  @override String get errorNotFound => 'Эч нерсе табылган жок';
  @override String get errorValidation => 'Киргизилген маалыматтарды текшериңиз';
  @override String get errorAuth => 'Кайра кирүү керек';
  @override String get errorUnknown => 'Белгисиз ката';
  @override String get retryAction => 'Кайталоо';
  @override String get offlineBanner => 'Тармак жок — сакталган маалыматтар көрсөтүлүүдө';
  @override String get offlineQueued => 'Тармак пайда болгондо жөнөтөбүз';
  @override String get loadingData => 'Жүктөлүүдө…';

  // Подключение счёта: итоги
  @override String get chargedTotal => 'Тандалгандар боюнча эсептелди';
  @override String get connectAnother => 'Дагы эсеп туташтыруу';
  @override String get backToAccounts => 'Менин эсептериме';

  // Демо-раздел профиля
  @override String get demoSection => 'Көрсөтүү үчүн';
  @override String get demoOffline => 'Тармаксыз режим';
  @override String get demoOfflineLead => 'Колдонмо офлайн кантип иштээрин көрсөтүү';
  @override String get demoDataSource => 'Маалымат булагы';
  @override String get demoDataMock => 'Ичине салынган демо-реестр';

  // Подключение счетов: предпросмотр, перенос, ошибки и пустые экраны
  @override String connectedPartly(int n, int all) => '$all эсептин $n туташтырылды';
  @override String get connectPartlyLead => 'Калгандары туташтырылган жок — себебин карап, кайталаңыз';
  @override String connectFailedFor(String title) => 'Болгон жок: $title';
  @override String get previewAction => 'Эсептөөлөрдү кароо';
  @override String get previewTitle => 'Эмне келе турганы';
  @override String get previewLead => 'Бул эсептөөлөр туташтыргандан кийин колдонмодо чыгат';
  @override String get accountNoInvalid => 'Жеке эсептин номерин текшериңиз';
  @override String accountNoFormat(String hint) => 'Форматы: $hint';
  @override String get accountClosed => 'Эсеп жеткирүүчүдө жабык';
  @override String get noObjectsTitle => 'Адегенде объект кошуңуз';
  @override String get noObjectsLead => 'Эсеп объектке — үйгө, батирге же кеңсеге туташат';
  @override String get createObjectAction => 'Объект түзүү';
  @override String get providerSearchHint => 'Аталышы же кызматы';
  @override String get pendingConnect => 'Байланыш пайда болгондо туташтырабыз';
  @override String get pendingDisconnect => 'Байланыш пайда болгондо өчүрөбүз';
  @override String get moveToObject => 'Башка объектке которуу';
  @override String get movedOk => 'Эсеп которулду';
  @override String disconnectUnpaid(String sum) => 'Эсепте $sum сом төлөнбөгөн эсептөө калды';
  @override String get disconnectLastForObject => 'Бул объекттин акыркы эсеби — өчүргөндөн кийин ал бош калат';
  @override String get syncHint => 'Эсептөөлөр көптөн бери жаңыртылган жок';
  @override String get retryOnlyFailed => 'Ийгиликсиздер үчүн кайталоо';
  @override String get pageNotFound => 'Барак табылган жок';
  @override String get pageNotFoundLead => 'Шилтеме эскирген окшойт. Башкы бетке кайтыңыз';
  @override String get payPending => 'Төлөм кабыл алынды, ырастап жатабыз';
  @override String get walletNotEnough => 'Капчыкта каражат жетишсиз';

  // Блокировка, биометрия, QR камерой
  @override String get lockTitle => 'Код-сырсөздү териңиз';
  @override String lockWrong(int left) => 'Код туура эмес. Калган аракет: $left';
  @override String get lockForgot => 'Кодду унуттуңузбу? Кайра кирүү';
  @override String get lockForgotLead => 'Код өчүрүлөт, телефон номери аркылуу кайра кирүү керек болот.';
  @override String get lockedOut => 'Код 5 жолу туура эмес терилди — кайра кириңиз';
  @override String get bioUnlockReason => 'ElTolomгө кирүү';
  @override String get bioUnlockBtn => 'Face ID же манжа изи';
  @override String bioPayReason(String sum) => '$sum сом төлөмдү ырастаңыз';
  @override String get payConfirmPin => 'Төлөө үчүн код-сырсөздү териңиз';
  @override String get bioUnavailable => 'Телефондо Face ID же манжа изи жөндөлгөн эмес';
  @override String get bioOnMsg => 'Face ID же манжа изи менен кирүү күйгүзүлдү';
  @override String get faceIdLead => 'Кирүүдө жана төлөөдө коддун ордуна';
  @override String get cameraDenied => 'Камерага уруксат жок. Телефондун жөндөөлөрүнөн уруксат бериңиз.';
  @override String get cameraNone => 'Бул түзмөктө камера жеткиликсиз';
  @override String get qrNotReceipt => 'Бул квитанциянын QR-коду эмес';
  @override String get qrUnknownProvider => 'ElTolomдө азырынча жок кызматтын квитанциясы';
  @override String get qrBadAccount => 'QRдагы эсеп кызматка туура келбейт — квитанцияны текшериңиз';
  @override String get qrTorch => 'Чырак';

  // Обновления приложения
  @override String get updateForceTitle => 'ElTolomдү жаңыртыңыз';
  @override String get updateForceLead => 'Бул версия мындан ары колдоого алынбайт: андагы төлөмдөр өтпөй калышы мүмкүн. Жаңыртуу бир мүнөт алат, эсептер жана тарых сакталат.';
  @override String get updateNow => 'Жаңыртуу';
  @override String get updateLater => 'Кийинчерээк';
  @override String updateSoftTitle(String v) => '$v версиясы чыкты';
  @override String whatsNewTitle(String v) => '$v версиясында эмне жаңы';
  @override String get whatsNewOk => 'Түшүнүктүү';
  @override String get updateNoStore => 'Google Play же App Store ачып, ElTolomдү жаңыртыңыз';

  // Оплата через банк
  @override String get payTest => 'Сыноо төлөмү, акча алынбайт';
  @override String get payTestChip => 'Сыноо төлөмү';
  @override String get payTestDone => 'Бул сыноо төлөмү болду: акча алынган жок';
  @override String get payConfirmed => 'Банк төлөмдү ырастады, акча кызматка барат';
  @override String get payDirect => 'Акча банкыңыздын колдонмосу аркылуу түз кызматтын өзүнө барат';
  @override String get paySeparate => 'Ар бир кызмат акчаны өз эсебине алат, ошондуктан төлөмдөр өзүнчө жүргүзүлөт';
  @override String get payNotReady => 'Бул кызмат азырынча колдонмодо төлөм кабыл албайт';
  @override String get payStarted => 'Төлөм башталган, экинчисинин кереги жок';
  @override String get payOpen => 'Төлөмдү ачуу';
  @override String get paysOpenTitle => 'Аягына чыкпаган төлөмдөр';
  @override String get payService => 'Кызмат';
  @override String get payViaBank => 'Банктын колдонмосу аркылуу';
  @override String payUntil(String time) => 'Төлөө мөөнөтү: $time';
  @override String get payPreparing => 'Банк төлөмдү даярдап жатат, бир нече секунд күтүңүз';
  @override String get payWaiting => 'Банктын ырастоосун күтүп жатабыз';
  @override String get payWaitingLead => 'Экранды жапсаңыз болот: квитанция төлөмдөр тарыхында пайда болот';
  @override String get payPickBank => 'Банкыңызды тандаңыз';
  @override String get payOpenPage => 'Төлөм барагын ачуу';
  @override String get payQrLead => 'Башка телефондон төлөө үчүн ушул QRди сканерлеңиз';
  @override String get payLinkFail => 'Ачылган жок. QR аркылуу төлөп көрүңүз';
  @override String get payNoLink => 'Байланыш жок, кайра текшеребиз';
  @override String get payChecking => 'Акча келди, кызмат төлөмдү текшерет';
  @override String get payCheckingLead => 'Төлөмдүн суммасы же убактысы дал келген жок. Экинчи жолу төлөбөңүз: кызматка чалып, квитанциянын номерин айтыңыз.';
  @override String get payExpired => 'Төлөө мөөнөтү бүттү';
  @override String get payExpiredLead => 'Банк төлөмдү азырынча ырастаган жок. Төлөп койгон болсоңуз, күтө туруңуз: ырастоо кийинчерээк келиши мүмкүн. Төлөй элек болсоңуз, кайра аракет кылыңыз.';
  @override String get payFailed => 'Төлөм ишке ашкан жок';
  @override String get payFailedLead => 'Банк төлөмдү ырастаган жок. Акча баары бир алынса, адегенде банкыңыздан сураңыз, андан кийин гана кайра төлөңүз.';
  @override String get payRefunded => 'Кызмат акчаны кайтарды';
  @override String get payRefundedLead => 'Бул төлөм эсепке алынган жок. Эсеп дагы эле төлөнө элек болсо, кайра төлөңүз.';
  @override String get payAlready => 'Буга чейин төлөнгөн';
  @override String get payAlreadyLead => 'Бул үчүн акча буга чейин келген, экинчи жолу төлөбөңүз. Квитанция төлөмдөр тарыхында.';
  @override String get payAgain => 'Кайра аракет кылуу';
  @override String get payTooOften => 'Аракет өтө көп болду. Бир нече мүнөт күтүңүз';
  @override String payOtherAmount(String sum) => 'Кызмат башка сумманы күтөт: $sum сом. Текшерип, кайра басыңыз';
  @override String get payNoBill => 'Бул номер боюнча кызмат эсептөө тапкан жок. Номерди текшериңиз';
  @override String get payOldAmount => 'Бул эсепти башка телефондон мурунку сумма менен төлөп жатышат. Жарым сааттан кийин аракет кылыңыз';
  @override String get payRefundedChip => 'Акча кайтарылды';
  @override String get payRefundedBill => 'Кызмат бул эсеп үчүн акчаны кайтарды, эсеп кайра төлөнө элек';
  @override String get payTicketsOff => 'Билеттерди азырынча колдонмодо төлөөгө болбойт';
  @override String get autopayNone => 'Азырынча автотөлөм жок';
  @override String get autopayNoneLead => 'Ар бир эсепти банкыңыздын колдонмосунда өзүңүз төлөйсүз';
}

String plural3(int n, String one, String few, String many) {
  final d = n % 10, h = n % 100;
  if (d == 1 && h != 11) return one;
  if (d >= 2 && d <= 4 && (h < 10 || h >= 20)) return few;
  return many;
}

const Map<String, String> _kyData = {
  "Дом": "Үй",
  "Родители": "Ата-энелер",
  "Квартира": "Батир",
  "Дача": "Дача",
  "Ош-Тазалык": "Ош-Тазалык",
  "Электросеть": "Электр тармагы",
  "Водоканал": "Суу каналы",
  "Садик «Балапан»": "«Балапан» бакчасы",
  "Свет родителей": "Ата-энелердин жарыгы",
  "Вода родителей": "Ата-энелердин суусу",
  "Вывоз мусора": "Таштанды чыгаруу",
  "Электроэнергия": "Электр энергиясы",
  "Холодная вода": "Муздак суу",
  "Природный газ": "Жаратылыш газы",
  "Домашний интернет": "Үй интернети",
  "Интернет и ТВ": "Интернет жана ТВ",
  "Мобильная связь": "Мобилдик байланыш",
  "Начисления по ИНН": "ИНН боюнча эсептөөлөр",
  "Коммунальные услуги": "Коммуналдык кызматтар",
  "Свет, вода, мусор, газ": "Жарык, суу, таштанды, газ",
  "Садик, школа, курсы": "Бакча, мектеп, курстар",
  "Оплата по шаблону на месяц": "Айлык шаблон боюнча төлөм",
  "Налоги и патент": "Салыктар жана патент",
  "Домашний интернет, телевидение": "Үй интернети, телекөрсөтүү",
  "O!, Beeline, MegaCom": "O!, Beeline, MegaCom",
  "Маркет и билеты": "Маркет жана билеттер",
  "События и кино в Оше": "Оштогу иш-чаралар жана кино",
  "Ошэлектро": "Ошэлектро",
  "Ошводоканал": "Ошсууканалы",
  "Газпром Кыргызстан": "Газпром Кыргызстан",
  "Школа №29": "№29 мектеп",
  "Питание и охрана": "Тамактануу жана коопсуздук",
  "Курсы английского Smart": "Smart англис тили курстары",
  "Абонемент на месяц": "Айлык абонемент",
  "Налоговая служба": "Салык кызматы",
  "Патент": "Патент",
  "Месячный патент предпринимателя": "Ишкердин айлык патенти",
  "Сайма Телеком": "Сайма Телеком",
  "MegaLine": "MegaLine",
  "Детский сад №14, Ош": "№14 бала бакча, Ош",
  "Кошелёк ElTolom": "ElTolom капчыгы",
  "Основная карта": "Негизги карта",
  "Дополнительная": "Кошумча",
  "Списание со счёта в банке": "Банктагы эсептен алуу",
  "Кошелёк оператора": "Оператордун капчыгы",
  "Получатель": "Алуучу",
  "ИНН": "ИНН",
  "Банк": "Банк",
  "БИК": "БИК",
  "Расчётный счёт": "Эсептешүү эсеби",
  "Лицевой счёт": "Жеке эсеп",
  "Назначение": "Дайындалышы",
  "Номер договора": "Келишим номери",
  "Класс и фамилия": "Класс жана фамилия",
  "Номер ученика": "Окуучунун номери",
  "Номер телефона": "Телефон номери",
  "Тариф": "Тариф",
  "Расход": "Чыгым",
  "Показания": "Көрсөткүчтөр",
  "Период": "Мезгил",
  "Концерт «Ош сезону»": "«Ош сезону» концерти",
  "Ошский драмтеатр": "Ош драма театры",
  "Народные и эстрадные песни": "Эл жана эстрада ырлары",
  "Кино: «Курманжан Датка»": "Кино: «Курманжан Датка»",
  "Кинотеатр «Ынтымак»": "«Ынтымак» кинотеатры",
  "Исторический фильм, 2 ч 10 мин": "Тарыхый тасма, 2 саат 10 мүнөт",
  "Футбол: «Алай» — «Абдыш-Ата»": "Футбол: «Алай» — «Абдыш-Ата»",
  "Стадион имени Ниязбекова": "Ниязбеков атындагы стадион",
  "Премьер-лига Кыргызстана": "Кыргызстандын Премьер-лигасы",
  "Детский спектакль «Алтын балык»": "«Алтын балык» балдар спектакли",
  "Театр кукол": "Куурчак театры",
  "Для детей от 4 лет": "4 жаштан жогорку балдар үчүн",
  "Супруг": "Жубайы",
  "Мама": "Апасы",
  "Браузер Chrome": "Chrome браузери",
  "сейчас": "азыр",
  "Ош, Кыргызстан": "Ош, Кыргызстан",
  "Бишкек, Кыргызстан": "Бишкек, Кыргызстан",
  "Проживающих": "Жашагандар",
  "5 человек": "5 адам",
  "41 сом с человека": "адамга 41 сом",
  "Итого": "Жыйынтык",
  "Начислено": "Эсептелди",
  // Сторисы на главной: теги, превью, время, заголовки и тексты кадров.
  "Сегодня": "Бүгүн",
  "Срок": "Мөөнөт",
  "Садик": "Бакча",
  "Афиша": "Афиша",
  "Совет": "Кеңеш",
  "Завтра\nбез воды": "Эртең\nсуу болбойт",
  "Оплатите\nдо 25-го": "25ине чейин\nтөлөңүз",
  "Октябрь\nуже открыт": "Октябрь\nачылды",
  "Концерт\n3 октября": "Концерт\n3-октябрда",
  "Счёт\nза минуту": "Эсеп\nбир мүнөттө",
  "ElTolom": "ElTolom",
  "Маркет ElTolom": "ElTolom маркети",
  "2 ч назад": "2 саат мурун",
  "вчера": "кечээ",
  "2 дня назад": "2 күн мурун",
  "3 дня назад": "3 күн мурун",
  "неделю назад": "бир жума мурун",
  "Смотреть адреса": "Даректерди көрүү",
  "Мои счета": "Менин эсептерим",
  "Открыть счета": "Эсептерди ачуу",
  "Настроить автоплатёж": "Автотөлөмдү жөндөө",
  "Оплатить садик": "Бакча үчүн төлөө",
  "История платежей": "Төлөмдөр тарыхы",
  "Купить билет": "Билет сатып алуу",
  "Мои билеты": "Менин билеттерим",
  "Подключить счёт": "Эсепти туташтыруу",
  "Семейный доступ": "Үй-бүлөлүк мүмкүнчүлүк",
  "Завтра без холодной воды": "Эртең муздак суу болбойт",
  "Какие дома отключают": "Кайсы үйлөр өчүрүлөт",
  "Счётчик тоже остановится": "Эсептегич да токтойт",
  "Оплатите до 25-го — без пени": "25ине чейин төлөңүз — айыпсыз",
  "Включите автоплатёж": "Автотөлөмдү күйгүзүңүз",
  "Оплата за октябрь уже открыта": "Октябрь үчүн төлөм ачылды",
  "Что входит в сумму": "Суммага эмне кирет",
  "Нужна справка для работы": "Жумуш үчүн маалымкат керекпи",
  "Билет — это QR в приложении": "Билет — колдонмодогу QR",
  "Подключите счёт за минуту": "Эсепти бир мүнөттө туташтырыңыз",
  "Дальше всё само": "Андан ары баары өзү",
  "Семья видит те же счета": "Үй-бүлө ошол эле эсептерди көрөт",
  "С 10:00 до 17:00 на ул. Курманжан Датка — плановый ремонт сети.\n\nНаберите воду заранее. Если воды не будет дольше, напишем ещё раз.": "Саат 10:00дөн 17:00гө чейин Курманжан Датка көчөсүндө пландуу оңдоо жүрөт.\n\nСууну алдын ала алып коюңуз. Эгер суу көбүрөөк убакытка жок болсо, дагы кабарлайбыз.",
  "Курманжан Датка: 200–240.\nМасалиева: 40–60.\nНавои: 12–34.\n\nЕсли вашего адреса нет в списке — вода будет как обычно.": "Курманжан Датка: 200–240.\nМасалиев: 40–60.\nНавои: 12–34.\n\nЭгер дарегиңиз тизмеде жок болсо — суу адаттагыдай болот.",
  "Показания за эти часы не начислят. Передавать ничего не нужно — мы пересчитаем сами.": "Бул сааттар үчүн көрсөткүч эсептелбейт. Эч нерсе өткөрүүнүн кереги жок — өзүбүз кайра эсептейбиз.",
  "За свет и воду пеня начинается с 26-го числа: 0,1% за каждый день.\n\nСейчас к оплате 4 919,44 сом по объекту «Дом».": "Жарык менен суу үчүн айып 26сынан башталат: күнүнө 0,1%.\n\nАзыр «Үй» объекти боюнча 4 919,44 сом төлөнүшү керек.",
  "ElTolom оплатит сам 25-го числа и пришлёт квитанцию. Выключить можно в любой момент.": "ElTolom 25инде өзү төлөп, квитанция жөнөтөт. Каалаган убакта өчүрсө болот.",
  "Сумма за месяц — 3 500 сом. Оплатить можно до 10 октября, квитанция придёт в приложение.": "Айлык сумма — 3 500 сом. 10-октябрга чейин төлөсө болот, квитанция колдонмого келет.",
  "Питание — 2 400 сом.\nУчебные материалы — 700 сом.\nОхрана — 400 сом.": "Тамактануу — 2 400 сом.\nОкуу материалдары — 700 сом.\nКоопсуздук — 400 сом.",
  "Квитанция из истории платежей подходит как подтверждение оплаты: её можно сохранить в PDF.": "Төлөмдөр тарыхындагы квитанция төлөмдүн ырастамасы катары жарайт: аны PDF форматында сактоого болот.",
  "3 октября, 19:00, Ошский драмтеатр.\nБилеты от 800 сом, места свободные.": "3-октябрь, 19:00, Ош драма театры.\nБилеттер 800 сомдон, орундар бош.",
  "Распечатывать ничего не нужно: на входе покажите QR с экрана. Вернуть билет можно за сутки до начала.": "Эч нерсе басып чыгаруунун кереги жок: киришке экрандагы QRди көрсөтүңүз. Билетти башталаардан бир күн мурун кайтарууга болот.",
  "Нажмите на значок услуги на главной, выберите «Подключить счёт» и введите номер с бумажной квитанции.": "Башкы беттеги кызматтын белгисин басып, «Эсепти туташтыруу» дегенди тандап, кагаз квитанциядагы номерди териңиз.",
  "Начисления будут приходить каждый месяц, а ElTolom напомнит о сроке и предупредит об отключениях по вашему адресу.": "Эсептөөлөр ай сайын келип турат, ElTolom мөөнөттү эскертет жана дарегиңиздеги өчүрүүлөр жөнүндө алдын ала кабарлайт.",
  "Добавьте супруга или родителей в семейный доступ — они увидят начисления и смогут оплатить со своей карты.": "Жубайыңызды же ата-энеңизди үй-бүлөлүк мүмкүнчүлүккө кошуңуз — алар эсептөөлөрдү көрүп, өз картасынан төлөй алышат.",
  "Март": "Март",

};

/// Названия месяцев на кыргызском (заимствованные формы, как в афишах Оша).
const _kyMonths = [
  'январь', 'февраль', 'март', 'апрель', 'май', 'июнь',
  'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'
];
const _kyShort = [
  'янв', 'фев', 'мар', 'апр', 'май', 'июн',
  'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'
];

/// Подпись расчётного периода на языке интерфейса.
///
/// Источник присылает период строкой («сентябрь 2026», «2026-09»); если её
/// удалось разобрать — подпись собирается заново на нужном языке, иначе
/// идёт через словарь [S.tr], как раньше.
extension PeriodLabel on S {
  String periodLabel(String raw, {DateTime? at}) {
    final p = at != null ? BillingPeriod.of(at) : BillingPeriod.tryParse(raw);
    return p == null ? tr(raw) : periodText(p.start);
  }
}
