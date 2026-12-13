import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../../core/constants/app_constants.dart';

/// Owns the WebSocket transport. It only moves text lines; the repository is
/// responsible for interpreting the coordinator protocol.
class WorkerSocketDataSource {
  WorkerSocketDataSource({
    this.connectTimeout = AppConstants.connectionTimeout,
  });

  final Duration connectTimeout;

  WebSocketChannel? _channel;
  WebSocketChannel? _connectingChannel;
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
    if (_open || _connectingChannel != null) {
      throw StateError('Already connecting or connected');
    }

    final Uri uri = Uri(scheme: 'ws', host: host, port: port, path: '/');
    final WebSocketChannel channel = IOWebSocketChannel.connect(
      uri,
      connectTimeout: connectTimeout,
      pingInterval: AppConstants.pingInterval,
    );
    _connectingChannel = channel;

    try {
      await channel.ready.timeout(connectTimeout);
    } on TimeoutException {
      _clearConnecting(channel);
      await _closeQuietly(channel);
      throw StateError(
        'Timed out after ${connectTimeout.inSeconds}s connecting to '
        'ws://$host:$port/. Check the IP, the WebSocket port and the Wi-Fi '
        'network.',
      );
    } catch (error) {
      _clearConnecting(channel);
      await _closeQuietly(channel);
      throw StateError(
        'Could not connect to ws://$host:$port/. Check that the Coordinator '
        'is running, the mobile WebSocket port is correct, and both devices '
        'are on the same network. ($error)',
      );
    }

    _clearConnecting(channel);
    await _subscription?.cancel();
    await _closeMessages();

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
        unawaited(_closeMessages());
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

    final WebSocketChannel? connecting = _connectingChannel;
    _connectingChannel = null;
    if (connecting != null) {
      await _closeQuietly(connecting);
    }

    await _subscription?.cancel();
    _subscription = null;

    final WebSocketChannel? channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink
            .close(ws_status.normalClosure, 'worker disconnect')
            .timeout(AppConstants.closeTimeout);
      } catch (_) {
        // The coordinator may already have closed its side after DISCONNECT.
        // A failed handshake can also make close() never complete, hence the
        // bounded wait above.
      }
    }

    await _closeMessages();
  }

  void _clearConnecting(WebSocketChannel channel) {
    if (identical(_connectingChannel, channel)) {
      _connectingChannel = null;
    }
  }

  Future<void> _closeMessages() async {
    final StreamController<String>? controller = _messages;
    _messages = null;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  Future<void> _closeQuietly(WebSocketChannel channel) async {
    try {
      await channel.sink
          .close(ws_status.normalClosure)
          .timeout(AppConstants.closeTimeout);
    } catch (_) {
      // A socket that never finished its handshake may never complete close().
      // The bounded wait keeps connection attempts from hanging forever.
    }
  }
}
