import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

enum MqttConnectionState { disconnected, connecting, connected, error }

class PiDeviceData {
  final String device;
  final String ip;
  final String wifiName;
  final String status;
  final DateTime receivedAt;

  PiDeviceData({
    required this.device,
    required this.ip,
    required this.wifiName,
    required this.status,
    required this.receivedAt,
  });

  factory PiDeviceData.fromJson(Map<String, dynamic> json) {
    return PiDeviceData(
      device: json['device'] ?? 'Unknown',
      ip: json['ip'] ?? 'N/A',
      wifiName: json['wifi-name'] ?? 'N/A',
      status: json['status'] ?? 'unknown',
      receivedAt: DateTime.now(),
    );
  }
}

class MqttService {
  static const String _broker = 'c32e31d58fb94fc6894f0a836fa250d2.s1.eu.hivemq.cloud';
  static const int _port = 8883;
  static const String _username = 'thuann';
  static const String _password = 'thuann66A';
  static const String _subscribeTopic = 'pi/status';
  static const String _publishTopic = 'pi/callback';

  late MqttServerClient _client;

  final _connectionStateController =
  StreamController<MqttConnectionState>.broadcast();
  final _deviceDataController = StreamController<PiDeviceData>.broadcast();
  final _logController = StreamController<String>.broadcast();

  Stream<MqttConnectionState> get connectionState =>
      _connectionStateController.stream;
  Stream<PiDeviceData> get deviceData => _deviceDataController.stream;
  Stream<String> get logs => _logController.stream;

  MqttConnectionState _currentState = MqttConnectionState.disconnected;
  MqttConnectionState get currentState => _currentState;

  String _generateClientId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    final suffix =
    List.generate(8, (_) => chars[rand.nextInt(chars.length)]).join();
    return 'flutter_pimon_$suffix';
  }

  void _log(String message) {
    final timestamp = DateTime.now().toIso8601String().substring(11, 19);
    _logController.add('[$timestamp] $message');
    // ignore: avoid_print
    print('[MqttService] $message');
  }

  void _setState(MqttConnectionState state) {
    _currentState = state;
    _connectionStateController.add(state);
  }

  Future<void> connect() async {
    if (_currentState == MqttConnectionState.connecting ||
        _currentState == MqttConnectionState.connected) {
      _log('Already connecting or connected, skipping.');
      return;
    }

    final clientId = _generateClientId();
    _log('Initializing client: $clientId');

    _client = MqttServerClient.withPort(_broker, clientId, _port);

    // ── TLS/SSL ────────────────────────────────────────────────────────────
    _client.secure = true;
    _client.securityContext = SecurityContext.defaultContext;

    // ── MQTT v5: set via withProtocolVersion(5) trong connectionMessage ────
    // (mqtt_client không có setProtocolV50(), đó là API của mqtt5_client)

    _client.keepAlivePeriod = 30;
    _client.connectTimeoutPeriod = 10000;
    _client.autoReconnect = true;
    _client.logging(on: false);

    // ── Build connection message với protocol version = 5 ──────────────────
    _client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .authenticateAs(_username, _password)
        .withProtocolVersion(5)
        .withWillTopic('pi/flutter_client/will')
        .withWillMessage('Flutter client disconnected unexpectedly')
        .withWillQos(MqttQos.atLeastOnce)
        .startClean();

    _client.onConnected = _onConnected;
    _client.onDisconnected = _onDisconnected;
    _client.onAutoReconnect = () {
      _log('Auto-reconnecting...');
      _setState(MqttConnectionState.connecting);
    };
    _client.onAutoReconnected = () {
      _log('Auto-reconnected successfully.');
      _setState(MqttConnectionState.connected);
      _subscribe();
    };

    _setState(MqttConnectionState.connecting);
    _log('Connecting to $_broker:$_port over TLS...');

    try {
      await _client.connect();
    } on HandshakeException catch (e) {
      // ✅ Phải catch HandshakeException TRƯỚC Exception chung
      _log('TLS handshake failed — check certificate: $e');
      _setState(MqttConnectionState.error);
      _client.disconnect();
    } on NoConnectionException catch (e) {
      // ✅ Tên đúng là NoConnectionException (không có tiền tố Mqtt)
      _log('MQTT connection refused: $e');
      _setState(MqttConnectionState.error);
      _client.disconnect();
    } on SocketException catch (e) {
      _log('Socket error — check broker address/port: $e');
      _setState(MqttConnectionState.error);
    } on Exception catch (e) {
      // Catch-all cho mọi Exception còn lại
      _log('Unexpected error during connect: $e');
      _setState(MqttConnectionState.error);
      _client.disconnect();
    }
  }

  void _subscribe() {
    _log('Subscribing to topic: $_subscribeTopic');
    _client.subscribe(_subscribeTopic, MqttQos.atLeastOnce);

    _client.updates
        ?.listen((List<MqttReceivedMessage<MqttMessage>> messages) {
      for (final msg in messages) {
        final recMess = msg.payload as MqttPublishMessage;
        final payload = MqttPublishPayload.bytesToStringAsString(
          recMess.payload.message,
        );
        _log('Received on [${msg.topic}]: $payload');
        _parsePayload(payload);
      }
    });
  }

  void _parsePayload(String raw) {
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final data = PiDeviceData.fromJson(json);
      _deviceDataController.add(data);
    } on FormatException catch (e) {
      _log('JSON parse error: $e — raw payload: $raw');
    } catch (e) {
      _log('Unexpected parse error: $e');
    }
  }

  void sendCallback() {
    if (_currentState != MqttConnectionState.connected) {
      _log('Cannot publish — not connected.');
      return;
    }
    const message = 'ok';
    final builder = MqttClientPayloadBuilder();
    builder.addString(message);
    _client.publishMessage(
      _publishTopic,
      MqttQos.atLeastOnce,
      builder.payload!,
    );
    _log('Published "$message" to topic: $_publishTopic');
  }

  void _onConnected() {
    _log('Connected to HiveMQ Cloud successfully!');
    _setState(MqttConnectionState.connected);
    _subscribe();
  }

  void _onDisconnected() {
    _log('Disconnected from broker.');
    if (_currentState != MqttConnectionState.error) {
      _setState(MqttConnectionState.disconnected);
    }
  }

  void disconnect() {
    _log('Disconnecting...');
    _client.disconnect();
    _setState(MqttConnectionState.disconnected);
  }

  void dispose() {
    disconnect();
    _connectionStateController.close();
    _deviceDataController.close();
    _logController.close();
  }
}