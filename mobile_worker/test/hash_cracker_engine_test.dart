import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/datasources/hash_cracker_engine.dart';
import 'package:mobile_worker/features/worker/data/datasources/keyspace_util.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';

ChunkTask taskFor({
  required int start,
  required int end,
  required String target,
  String charset = 'abcdefghijklmnopqrstuvwxyz0123456789',
  int length = 5,
}) {
  return ChunkTask(
    start: start,
    end: end,
    targetHash: target,
    charset: charset,
    length: length,
  );
}

Future<ChunkRunResult> run(
  HashCrackerEngine engine,
  ChunkTask task, {
  ChunkCancellation? cancellation,
  void Function(int)? onProgress,
}) {
  return engine.process(
    task,
    onProgress: onProgress ?? (_) {},
    cancellation: cancellation ?? ChunkCancellation(),
  );
}

void main() {
  group('HashCrackerEngine SHA-256 brute force', () {
    final HashCrackerEngine engine = HashCrackerEngine(maxIsolates: 1);

    test('finds the lower-bound Java test vector "aaaaa"', () async {
      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: 0,
          end: 1,
          target: 'ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2',
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, 'aaaaa');
      expect(result.hashesComputed, 1);
      expect(result.cancelled, isFalse);
    });

    test('finds the upper-bound Java test vector "99999"', () async {
      final int index =
          KeyspaceUtil.keyspaceSize('abcdefghijklmnopqrstuvwxyz0123456789', 5) -
          1;

      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: index,
          end: index + 1,
          target: 'fd5f56b40a79a385708428e7b32ab996a681080a166a2206e750eb4819186145',
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, '99999');
      expect(result.hashesComputed, 1);
    });

    test('finds the medium Java test vector "z9x2a"', () async {
      const String charset = 'abcdefghijklmnopqrstuvwxyz0123456789';
      int index = 0;
      for (final String digit in 'z9x2a'.split('')) {
        index = index * charset.length + charset.indexOf(digit);
      }

      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: index,
          end: index + 1,
          target: '4bb69746315810346f5e4262a0c4e3bc5ee6e609625c9afee2b32b9e06fbd75f',
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, 'z9x2a');
      expect(result.hashesComputed, 1);
    });

    test('finds a candidate inside the range', () async {
      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: 0,
          end: 9,
          target: '970f519c2cadbcefb1e81694f904bc6229dd2a8300e98c6d0d4fc4bfca584140',
          charset: 'abc',
          length: 2,
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, 'ba');
      expect(result.hashesComputed, 4);
    });

    test('respects half-open [start, end) boundaries', () async {
      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: 3,
          end: 6,
          target: '970f519c2cadbcefb1e81694f904bc6229dd2a8300e98c6d0d4fc4bfca584140',
          charset: 'abc',
          length: 2,
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, 'ba');
      expect(result.hashesComputed, 1);
    });

    test('returns NOT_FOUND after exhausting the chunk', () async {
      final List<int> progress = <int>[];
      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: 0,
          end: 5,
          target: '0000000000000000000000000000000000000000000000000000000000000000',
          charset: 'abc',
          length: 2,
        ),
        onProgress: progress.add,
      );

      expect(result.found, isFalse);
      expect(result.password, isNull);
      expect(result.hashesComputed, 5);
      expect(result.cancelled, isFalse);
      expect(progress, contains(5));
    });

    test('parallel isolates still find the target', () async {
      final HashCrackerEngine parallel = HashCrackerEngine(maxIsolates: 4);
      final ChunkRunResult result = await run(
        parallel,
        taskFor(
          start: 0,
          end: 27,
          target: '6548d955790a22925c1e23508ec4e2bffb8e45d80261b4b2c1f9d8c9b0d152b6',
          charset: 'abc',
          length: 3,
        ),
      );

      expect(result.found, isTrue);
      expect(result.password, 'cab');
      expect(result.hashesComputed, greaterThan(0));
    });

    test('a pre-cancelled run does no work', () async {
      final ChunkCancellation cancellation = ChunkCancellation()..cancel();

      final ChunkRunResult result = await run(
        engine,
        taskFor(
          start: 0,
          end: 100,
          target: '0000000000000000000000000000000000000000000000000000000000000000',
          charset: 'abc',
          length: 3,
        ),
        cancellation: cancellation,
      );

      expect(result.cancelled, isTrue);
      expect(result.hashesComputed, 0);
    });

    test('cancellation stops running isolates', () async {
      final HashCrackerEngine parallel = HashCrackerEngine(maxIsolates: 2);
      final ChunkCancellation cancellation = ChunkCancellation();

      final Future<ChunkRunResult> future = parallel.process(
        taskFor(
          start: 0,
          end: 2000000,
          target: '0000000000000000000000000000000000000000000000000000000000000000',
        ),
        onProgress: (_) {},
        cancellation: cancellation,
      );

      Timer(const Duration(milliseconds: 30), cancellation.cancel);
      final ChunkRunResult result = await future.timeout(
        const Duration(seconds: 10),
      );

      expect(result.cancelled, isTrue);
      expect(result.found, isFalse);
    });
  });
}
