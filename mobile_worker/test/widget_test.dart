import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/core/theme/app_theme.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';
import 'package:mobile_worker/features/worker/data/models/coordinator_event.dart';
import 'package:mobile_worker/features/worker/logic/worker_state.dart';
import 'package:mobile_worker/features/worker/ui/screens/connection_screen.dart';
import 'package:mobile_worker/features/worker/ui/screens/worker_screen.dart';
import 'package:mobile_worker/main.dart';

import 'fakes/fake_chunk_engine.dart';
import 'fakes/fake_worker_repository.dart';
import 'fakes/test_cubit_factory.dart';

const ChunkTask task = ChunkTask(
  start: 0,
  end: 27,
  targetHash:
      '6548d955790a22925c1e23508ec4e2bffb8e45d80261b4b2c1f9d8c9b0d152b6',
  charset: 'abc',
  length: 3,
);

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
    expect(find.text('COORDINATOR IP ADDRESS'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('NOT CONNECTED'), findsOneWidget);
  });

  testWidgets('connecting shows progress and then the dashboard', (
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

    repository.connectGate = Completer<void>();
    await tester.enterText(find.byType(TextField).at(0), '192.168.1.10');
    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await tester.pump();
    await tester.pump();

    expect(find.text('CONNECTING'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    repository.connectGate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Mobile Worker'), findsOneWidget);
    expect(find.text('Connection'), findsOneWidget);
    expect(find.text('Worker ID'), findsOneWidget);
    expect(find.text('Recent activity'), findsOneWidget);
    expect(find.text('CONNECTED'), findsOneWidget);
  });

  testWidgets('a timeout state shows an actionable error', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final WorkerState state = WorkerState.initial().copyWith(
      status: WorkerStatus.error,
      host: '192.168.1.10',
      port: 5001,
      errorMessage:
          'Timed out after 10s connecting to ws://192.168.1.10:5001/. '
          'Check the IP, the WebSocket port and the Wi-Fi network.',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: ConnectionScreen(state: state),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ERROR'), findsOneWidget);
    expect(find.textContaining('Timed out'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('192.168.1.10'), findsWidgets);
  });

  testWidgets('the dashboard shows working worker data', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final WorkerState state = WorkerState.initial().copyWith(
      status: WorkerStatus.working,
      isConnected: true,
      host: '192.168.1.10',
      port: 5001,
      cores: 8,
      workerId: 'mobile-android-abc123',
      chunk: task,
      hashesDone: 12,
      hashRate: 1234,
      progress: 0.44,
      connectedAt: DateTime(2026, 1, 1, 12),
      activity: <ActivityEntry>[
        ActivityEntry.now('Chunk [0, 27) assigned (27 candidates)'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: WorkerScreen(state: state),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('WORKING'), findsOneWidget);
    expect(find.text('HASH RATE'), findsOneWidget);
    expect(find.text('HASHES DONE'), findsOneWidget);
    expect(find.text('Chunk progress'), findsOneWidget);
    expect(find.text('Current chunk'), findsOneWidget);
    expect(find.text('0 - 27'), findsWidgets);
    expect(find.text('Disconnect'), findsOneWidget);
  });

  testWidgets('a disconnected state returns to a usable connection screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final WorkerState state = WorkerState.initial().copyWith(
      status: WorkerStatus.disconnected,
      host: '192.168.1.10',
      port: 5001,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: ConnectionScreen(state: state),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DISCONNECTED'), findsOneWidget);
    expect(find.text('Disconnected. Ready to reconnect.'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('192.168.1.10'), findsWidgets);
  });
}
