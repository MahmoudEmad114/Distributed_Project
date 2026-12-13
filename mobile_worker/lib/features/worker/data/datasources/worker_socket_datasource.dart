import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../../core/constants/app_constants.dart';

/// Owns the WebSocket transport. It only moves text lines; the repository is
/// responsible for interpreting the coordinator protocol.
class WorkerSocketDataSource {
  WebSocketChannel? _channel;
  StreamController<String>? _messages;
  StreamSubscription<dynamic>? _subscription;
  bool _open = false;

  bool get isConnected => _open;

  Stream<String> get messages {
    final StreamController<String>? controller = _messages;
    if (controller == null) {
      throw StateError('Not connected');
    }
    return controller.stream;
  }

  Future<void> connect({required String host, required int port}) async {
    if (_open) {
      throw StateError('Already connected');
    }

    final Uri uri = Uri(scheme: 'ws', host: host, port: port, path: '/');
    final WebSocketChannel channel = WebSocketChannel.connect(uri);

    try {
      await channel.ready.timeout(AppConstants.connectionTimeout);
    } on TimeoutException {
      await _closeQuietly(channel);
      throw StateError(
        'Timed out connecting to $host:$port. Check the IP, port and Wi-Fi network.',
      );
    } catch (error) {
      await _closeQuietly(channel);
      throw StateError(
        'Could not connect to $host:$port. Check that the coordinator is running '
        'and reachable on the same network. ($error)',
      );
    }

    await _subscription?.cancel();
    await _messages?.close();

    _channel = channel;
    _open = true;
    _messages = StreamController<String>.broadcast();

    _subscription = channel.stream.listen(
      (dynamic data) {
        if (data is String) {
          _messages?.add(data);
        } else if (data is List<int>) {
          _messages?.add(utf8.decode(data));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _open = false;
        _messages?.addError(StateError('Connection error: $error'));
      },
      onDone: () {
        _open = false;
        _messages?.close();
      },
      cancelOnError: false,
    );
  }

  void sendLine(String line) {
    final WebSocketChannel? channel = _channel;
    if (!_open || channel == null) {
      throw StateError('Connection is not open');
    }
    channel.sink.add(line);
  }

  Future<void> close() async {
    _open = false;
    await _subscription?.cancel();
    _subscription = null;

    final WebSocketChannel? channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'worker disconnect')
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // The coordinator may already have closed its side after DISCONNECT.
      }
    }

    await _messages?.close();
    _messages = null;
  }

  Future<void> _closeQuietly(WebSocketChannel channel) async {
    try {
      await channel.sink.close(ws_status.normalClosure);
    } catch (_) {
      // The connection never became usable.
    }
  }
}
