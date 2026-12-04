import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinship/ui/components.dart';

Widget host(Widget child) => CupertinoApp(home: CupertinoPageScaffold(child: Center(child: child)));

void main() {
  testWidgets('KButton shows a spinner while its async action runs', (tester) async {
    var done = false;
    await tester.pumpWidget(host(KButton('Save', onPressed: () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      done = true;
    })));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('KCodeInput reports a complete code', (tester) async {
    String? code;
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.all(16), child: KCodeInput(onCompleted: (c) => code = c))));
    await tester.enterText(find.byType(CupertinoTextField), '123456');
    await tester.pump();
    expect(code, '123456');
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('KBattery announces level for VoiceOver', (tester) async {
    await tester.pumpWidget(host(const KBattery(level: 8)));
    expect(find.bySemanticsLabel('Battery 8 percent'), findsOneWidget);
  });
}
