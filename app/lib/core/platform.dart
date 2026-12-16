import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Приложение запущено на телефоне (Android или iOS), а не в браузере,
/// на компьютере или в тестах. Камера, биометрия и push есть только здесь.
bool get runsOnPhone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
