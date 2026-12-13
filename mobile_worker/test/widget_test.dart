import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/main.dart';

import 'fakes/fake_chunk_engine.dart';
import 'fakes/fake_worker_repository.dart';
import 'fakes/test_cubit_factory.dart';

void main() {
  testWidgets('shows the connection screen with coordinator inputs', (
    WidgetTester tester,
  ) async {
    final FakeWorkerRepository repository = FakeWorkerRepository();
    final FakeChunkEngine engine = FakeChunkEngine();
    final cubit = buildTestCubit(repository: repository, engine: engine);
    addTearDown(cubit.close);

    await tester.pumpWidget(MobileWorkerApp(workerCubit: cubit));
    await tester.pumpAndSettle();

    expect(find.text('Mobile Worker'), findsOneWidget);
    expect(find.text('Coordinator connection'), findsOneWidget);
    expect(find.text('Coordinator IP address'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('connecting switches to the worker dashboard', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final FakeWorkerRepository repository = FakeWorkerRepository();
    final FakeChunkEngine engine = FakeChunkEngine();
    final cubit = buildTestCubit(repository: repository, engine: engine);
    addTearDown(cubit.close);

    await tester.pumpWidget(MobileWorkerApp(workerCubit: cubit));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '192.168.1.10');
    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Connection'), findsOneWidget);
    expect(find.text('Worker ID'), findsOneWidget);
    expect(find.text('Recent activity'), findsOneWidget);
  });
}
