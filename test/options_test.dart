import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podcarp/ui/widgets/common.dart';

void main() {
  testWidgets('los menús largos caben en pantallas pequeñas con letra grande', (t) async {
    t.view.physicalSize = const Size(320, 480);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(2)), child: w!),
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    showOptions<void>(ctx, 'Temporizador', (_) => [for (var i = 0; i < 9; i++) ListTile(title: Text('Opción $i'))]);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.scrollUntilVisible(find.text('Opción 8'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Opción 8').hitTestable(), findsOneWidget);
  });
}
