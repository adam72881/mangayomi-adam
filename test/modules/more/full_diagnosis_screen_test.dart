import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/more/settings/browse/full_diagnosis_screen.dart';
import 'package:mangayomi/services/diagnosis_upload.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_checks.dart';
import 'package:mangayomi/services/diagnostics/full_diagnosis.dart';

class _ScreenTask extends FullDiagnosis {
  int starts = 0;
  int uploads = 0;

  @override
  Future<void> run() async {
    starts++;
    running = true;
    current = 'LiveCamRips';
    results.add(
      const CheckResult([CheckPart(CheckStep.device, CheckState.ok)]),
    );
    notifyListeners();
  }

  void finish({bool configure = false}) {
    results.add(
      const CheckResult([
        CheckPart(
          CheckStep.popular,
          CheckState.denied,
          requests: [
            RequestFact('livecamrips.to', CheckState.denied, 350, status: 403),
          ],
        ),
        CheckPart(CheckStep.detail, CheckState.skipped),
      ], id: 9284011653),
    );
    total = results.length;
    packet = DiagnosisPacket('tecnico', DateTime.utc(2026));
    deliveryError = DiagnosisUploadError(
      'Invio non confermato',
      configure: configure,
    );
    running = false;
    notifyListeners();
  }

  @override
  Future<void> send() async {
    uploads++;
    deliveryError = null;
    sentTo = '$publicDiagnosisRepo · $publicDiagnosisBranch · ${packet!.name}';
    notifyListeners();
  }
}

void main() {
  Future<_ScreenTask> open(WidgetTester tester) async {
    final task = _ScreenTask();
    await tester.binding.setSurfaceSize(const Size(375, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: FullDiagnosisScreen(create: () => task)),
    );
    await tester.pump();
    expect(task.starts, 1);
    expect(find.text('LiveCamRips'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    return task;
  }

  testWidgets('Parte senza secondo tasto; Annulla non invia dati', (
    tester,
  ) async {
    final task = await open(tester);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nessun rapporto inviato'), findsOneWidget);
    expect(task.uploads, 0);
    expect(task.starts, 1);
  });

  testWidgets(
    'Le fasi sono leggibili su schermo piccolo e il reinvio non avvia di nuovo la diagnosi',
    (tester) async {
      final task = await open(tester);
      task.finish();
      await tester.pumpAndSettle();
      expect(find.text('Diagnosi completata'), findsOneWidget);
      await tester.tap(find.text('Riprova invio'));
      await tester.pumpAndSettle();
      expect(find.text('Rapporto cifrato inviato a GitHub.'), findsOneWidget);
      expect(find.text('Riprova invio'), findsNothing);
      await tester.tap(find.text('LiveCamRips'));
      await tester.pumpAndSettle();
      expect(find.textContaining('HTTP 403'), findsOneWidget);
      expect(find.textContaining('nessuna verifica rilevata'), findsWidgets);
      expect(task.uploads, 1);
      expect(task.starts, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Configurazione unica: destinazione pubblica fissa, token oscurato, invio immediato',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final task = await open(tester);
      task.finish(configure: true);
      await tester.pumpAndSettle();
      final inputs = find.byType(TextField);
      expect(inputs, findsOneWidget);
      expect(
        find.text('adam72881/mangayomi-adam · ramo diagnosi'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(inputs).obscureText, isTrue);
      await tester.enterText(inputs, 'valore-locale');
      final save = find.text('Salva e invia il rapporto');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        await secureStorage.read(key: publicDiagnosisTokenKey),
        'valore-locale',
      );
      expect(await secureStorage.read(key: diagnosisTokenKey), isNull);
      expect(task.uploads, 1);
      expect(task.starts, 1);
      expect(find.textContaining('valore-locale'), findsNothing);
      expect(find.textContaining('inviato a GitHub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'La sospensione non produce un rapporto parziale né un secondo avvio',
    (tester) async {
      final task = await open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(task.cancelled, isTrue);
      expect(task.uploads, 0);
      expect(task.starts, 1);
    },
  );
}
