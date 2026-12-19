import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'logger.dart';
import 'platform.dart';

/// Что про обновления умеет устройство. Контракт, а не класс: в тестах —
/// подмена с заданной версией, на телефоне — [DeviceUpdatePlatform].
abstract class UpdatePlatform {
  /// 'android', 'ios' или '' — по этому ключу берётся ссылка на магазин.
  String get platform;

  /// Версия установленного приложения («1.0.0»).
  Future<String> currentVersion();

  /// Обновление средствами Google Play прямо в приложении. false —
  /// недоступно (не Android, установлено не из Play, Play не видит новой
  /// версии): тогда открываем страницу в магазине.
  Future<bool> playUpdate({required bool immediate});

  /// Открыть ссылку во внешнем приложении (магазин).
  Future<bool> openUrl(String url);
}

class DeviceUpdatePlatform implements UpdatePlatform {
  const DeviceUpdatePlatform();

  @override
  String get platform => !runsOnPhone ? '' : (Platform.isAndroid ? 'android' : 'ios');

  @override
  Future<String> currentVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (e) {
      Log.w('update', 'версия приложения не прочиталась: $e');
      return '';
    }
  }

  @override
  Future<bool> playUpdate({required bool immediate}) async {
    if (kIsWeb || !runsOnPhone || !Platform.isAndroid) return false;
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability != UpdateAvailability.updateAvailable) return false;
      if (immediate && info.immediateUpdateAllowed) {
        return await InAppUpdate.performImmediateUpdate() == AppUpdateResult.success;
      }
      if (info.flexibleUpdateAllowed) {
        if (await InAppUpdate.startFlexibleUpdate() != AppUpdateResult.success) return false;
        // Скачалось в фоне — ставим: приложение перезапустится само.
        await InAppUpdate.completeFlexibleUpdate();
        return true;
      }
      return false;
    } catch (e) {
      // Установлено не из Google Play (APK, эмулятор) — Play Core отказывает.
      Log.w('update', 'обновление через Google Play недоступно: $e');
      return false;
    }
  }

  @override
  Future<bool> openUrl(String url) async {
    try {
      return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      Log.w('update', 'не открылась ссылка магазина: $e');
      return false;
    }
  }
}
