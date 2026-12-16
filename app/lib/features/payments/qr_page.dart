import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/qr_receipt.dart';
import '../../state/providers.dart';
import 'new_payment_page.dart' show NewPaymentArgs;

/// QR, который печатает 1С Ошводоканала на квитанции Токтогуловой:
/// по нему проходит и пример в вебе, и демо-кнопка на телефоне — тем же
/// разбором, что и живая камера.
const sampleReceiptQr = 'ST00012|Name=МП «Ошводоканал»|PayeeINN=02212199410063|PersAcc=31-01187|Sum=20500';

/// Оплата по QR с бумажной квитанции.
///
/// На телефоне — живая камера (пакет mobile_scanner). В вебе и в тестах
/// камеры нет: рамка видоискателя и пример квитанции, чтобы путь оплаты
/// проходился целиком.
class QrPage extends ConsumerStatefulWidget {
  const QrPage({super.key});

  @override
  ConsumerState<QrPage> createState() => _QrPageState();
}

class _QrPageState extends ConsumerState<QrPage> {
  MobileScannerController? _camera;
  bool _done = false;
  String? _lastRaw;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (ref.read(cameraScanProvider)) {
      _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  void _handle(String raw) {
    if (_done || raw == _lastRaw) return;
    _lastRaw = raw;
    final s = S.of(context);
    final r = parseReceiptQr(raw, ref.read(catalogNowProvider));
    final receipt = r.receipt;
    if (receipt == null) {
      HapticFeedback.heavyImpact();
      setState(() => _problem = switch (r.problem!) {
            QrProblem.notReceipt => s.qrNotReceipt,
            QrProblem.unknownProvider => s.qrUnknownProvider,
            QrProblem.badAccount => s.qrBadAccount,
          });
      return;
    }
    _done = true;
    HapticFeedback.mediumImpact();
    _camera?.stop();
    showAppSnack(context, s.qrFound);
    context.pushReplacement(
      '/new-payment',
      extra: NewPaymentArgs(
        providerId: receipt.provider.id,
        account: receipt.account,
        amount: receipt.amount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final camera = _camera;
    return Scaffold(
      backgroundColor: context.c.heroBg,
      extendBodyBehindAppBar: camera != null,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
        title: Text(s.qrPay),
        actions: [
          if (camera != null)
            IconButton(
              tooltip: s.qrTorch,
              onPressed: () => camera.toggleTorch(),
              icon: const Icon(Icons.flashlight_on_rounded),
            ),
        ],
      ),
      body: Stack(
        children: [
          if (camera != null)
            Positioned.fill(
              child: MobileScanner(
                controller: camera,
                onDetect: (capture) {
                  final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
                  if (raw != null) _handle(raw);
                },
                errorBuilder: (context, error) => _CameraError(
                  text: error.errorCode == MobileScannerErrorCode.permissionDenied ? s.cameraDenied : s.cameraNone,
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                const _Viewfinder(),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    _problem ?? s.qrLead,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      fontWeight: _problem == null ? FontWeight.w500 : FontWeight.w700,
                      color: _problem == null ? Colors.white.withValues(alpha: .8) : const Color(0xFFFFC2B8),
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Brand.gutter, 0, Brand.gutter, 20),
                  child: Column(
                    children: [
                      if (camera == null) ...[
                        Tip(s.cameraStub, icon: Icons.photo_camera_outlined),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => _handle(sampleReceiptQr),
                            icon: const Icon(Icons.qr_code_2_rounded),
                            label: Text(s.qrDemoBtn),
                          ),
                        ),
                      ] else
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: Colors.white),
                          onPressed: () => _handle(sampleReceiptQr),
                          child: Text(s.qrDemoBtn),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: context.c.heroBg,
        child: Align(
          alignment: const Alignment(0, -.75),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Brand.gutter, 100, Brand.gutter, 0),
            child: Tip(text, icon: Icons.no_photography_outlined, tone: ChipTone.warn),
          ),
        ),
      );
}

class _Viewfinder extends StatelessWidget {
  const _Viewfinder();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 236,
        height: 236,
        child: CustomPaint(painter: _FramePainter(), child: const SizedBox.expand()),
      );
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Brand.primary
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const len = 44.0;
    final w = size.width, h = size.height;
    void corner(double x, double y, double dx, double dy) {
      canvas.drawLine(Offset(x, y), Offset(x + dx * len, y), p);
      canvas.drawLine(Offset(x, y), Offset(x, y + dy * len), p);
    }

    corner(2, 2, 1, 1);
    corner(w - 2, 2, -1, 1);
    corner(2, h - 2, 1, -1);
    corner(w - 2, h - 2, -1, -1);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(2, 2, w - 4, h - 4), const Radius.circular(20)),
      Paint()
        ..color = Colors.white.withValues(alpha: .12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}
