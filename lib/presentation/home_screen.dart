import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myapp/mqtt/mqtt_service.dart';

class HomeScreen extends StatefulWidget {
  final MqttService mqttService;

  const HomeScreen({super.key, required this.mqttService});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  final List<String> _logs = [];
  bool _showLogs = false;

  // ── Colours ────────────────────────────────────────────────────────────────
  static const Color _bg = Color(0xFF0D1117);
  static const Color _surface = Color(0xFF161B22);
  static const Color _card = Color(0xFF1C2333);
  static const Color _accent = Color(0xFF00C896);
  static const Color _accentBlue = Color(0xFF388BFD);
  static const Color _textPrimary = Color(0xFFE6EDF3);
  static const Color _textSecondary = Color(0xFF8B949E);
  static const Color _danger = Color(0xFFF85149);
  static const Color _warn = Color(0xFFD29922);
  static const Color _border = Color(0xFF30363D);

  @override
  void initState() {
    super.initState();

    // Pulse animation for "connecting" state
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Collect logs
    widget.mqttService.logs.listen((log) {
      if (mounted) {
        setState(() {
          _logs.insert(0, log);
          if (_logs.length > 100) _logs.removeLast();
        });
      }
    });

    // Auto-connect on launch
    widget.mqttService.connect();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    widget.mqttService.dispose();
    super.dispose();
  }

  // ── State helpers ──────────────────────────────────────────────────────────
  Color _stateColor(MqttConnectionState s) => switch (s) {
    MqttConnectionState.connected => _accent,
    MqttConnectionState.connecting => _warn,
    MqttConnectionState.error => _danger,
    MqttConnectionState.disconnected => _textSecondary,
  };

  IconData _stateIcon(MqttConnectionState s) => switch (s) {
    MqttConnectionState.connected => Icons.cloud_done_rounded,
    MqttConnectionState.connecting => Icons.cloud_sync_rounded,
    MqttConnectionState.error => Icons.cloud_off_rounded,
    MqttConnectionState.disconnected => Icons.cloud_off_outlined,
  };

  String _stateLabel(MqttConnectionState s) => switch (s) {
    MqttConnectionState.connected => 'Đã kết nối',
    MqttConnectionState.connecting => 'Đang kết nối...',
    MqttConnectionState.error => 'Lỗi kết nối',
    MqttConnectionState.disconnected => 'Mất kết nối',
  };

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          // Connection status bar
          _buildStatusBanner(),
          // Main scrollable content
          Expanded(
            child: StreamBuilder<PiDeviceData>(
              stream: widget.mqttService.deviceData,
              builder: (context, snapshot) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    _buildBrokerInfoCard(),
                    const SizedBox(height: 16),
                    if (snapshot.hasData) ...[
                      _buildDeviceCard(snapshot.data!),
                      const SizedBox(height: 16),
                      _buildNetworkCard(snapshot.data!),
                      const SizedBox(height: 16),
                      _buildTimestampRow(snapshot.data!),
                    ] else
                      _buildWaitingCard(),
                    const SizedBox(height: 16),
                    // Log panel
                    _buildLogPanel(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      // ── FAB: Send Callback ───────────────────────────────────────────────
      floatingActionButton: StreamBuilder<MqttConnectionState>(
        stream: widget.mqttService.connectionState,
        initialData: widget.mqttService.currentState,
        builder: (context, snapshot) {
          final isConnected = snapshot.data == MqttConnectionState.connected;
          return FloatingActionButton.extended(
            onPressed: isConnected
                ? () {
              HapticFeedback.mediumImpact();
              widget.mqttService.sendCallback();
              _showSentSnackbar();
            }
                : null,
            backgroundColor: isConnected ? _accent : _textSecondary,
            foregroundColor: Colors.black,
            elevation: isConnected ? 8 : 2,
            icon: const Icon(Icons.send_rounded, size: 20),
            label: const Text(
              'Send Callback',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          );
        },
      ),
    );
  }

  // ── App Bar ────────────────────────────────────────────────────────────────
  AppBar _buildAppBar() {
    return AppBar(
      backgroundColor: _surface,
      elevation: 0,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _accent.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.developer_board_rounded,
                color: _accent, size: 20),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: const Text(
              'Pi Monitor',
              style: TextStyle(
                color: _textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 18,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
      actions: [
        // Reconnect button
        StreamBuilder<MqttConnectionState>(
          stream: widget.mqttService.connectionState,
          initialData: widget.mqttService.currentState,
          builder: (context, snapshot) {
            final state = snapshot.data!;
            if (state == MqttConnectionState.disconnected ||
                state == MqttConnectionState.error) {
              return IconButton(
                icon: const Icon(Icons.refresh_rounded, color: _accent),
                tooltip: 'Kết nối lại',
                onPressed: () => widget.mqttService.connect(),
              );
            }
            return const SizedBox.shrink();
          },
        ),
        IconButton(
          icon: Icon(
            _showLogs ? Icons.terminal : Icons.terminal_outlined,
            color: _showLogs ? _accentBlue : _textSecondary,
          ),
          tooltip: 'Toggle logs',
          onPressed: () => setState(() => _showLogs = !_showLogs),
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: _border),
      ),
    );
  }

  // ── Status Banner ──────────────────────────────────────────────────────────
  Widget _buildStatusBanner() {
    return StreamBuilder<MqttConnectionState>(
      stream: widget.mqttService.connectionState,
      initialData: widget.mqttService.currentState,
      builder: (context, snapshot) {
        final state = snapshot.data!;
        final color = _stateColor(state);
        final isConnecting = state == MqttConnectionState.connecting;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          color: color.withOpacity(0.12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              // Pulsing dot
              AnimatedBuilder(
                animation: _pulseAnimation,
                builder: (_, __) => Opacity(
                  opacity: isConnecting ? _pulseAnimation.value : 1.0,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withOpacity(0.5),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Icon(_stateIcon(state), color: color, size: 16),
              const SizedBox(width: 6),
              Text(
                _stateLabel(state),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  letterSpacing: 0.3,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  'HiveMQ Cloud · MQTT v5',
                  style: TextStyle(
                    color: _textSecondary,
                    fontSize: 11,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Broker Info ────────────────────────────────────────────────────────────
  Widget _buildBrokerInfoCard() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(Icons.cloud_rounded, 'Broker', _accentBlue),
          const SizedBox(height: 12),
          _infoRow('Host', 'c32e31d58fb...hivemq.cloud', truncate: true),
          _divider(),
          _infoRow('Port', '8883 (TLS/SSL)'),
          _divider(),
          _infoRow('Protocol', 'MQTT v5'),
          _divider(),
          _infoRow('User', 'thuann'),
          _divider(),
          _infoRow('Subscribe', 'pi/status'),
          _divider(),
          _infoRow('Publish', 'pi/callback'),
        ],
      ),
    );
  }

  // ── Waiting for data card ──────────────────────────────────────────────────
  Widget _buildWaitingCard() {
    return _glassCard(
      child: Column(
        children: [
          const SizedBox(height: 24),
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (_, __) => Opacity(
              opacity: _pulseAnimation.value,
              child: Icon(
                Icons.developer_board_rounded,
                color: _textSecondary,
                size: 48,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Chờ dữ liệu từ Raspberry Pi...',
            style: TextStyle(
              color: _textSecondary,
              fontSize: 14,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Topic: pi/status',
            style: TextStyle(
              color: _accent.withOpacity(0.7),
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ── Device Card ────────────────────────────────────────────────────────────
  Widget _buildDeviceCard(PiDeviceData data) {
    final isOnline = data.status.toLowerCase() == 'online';
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _sectionHeader(Icons.memory_rounded, 'Device', _accent),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (isOnline ? _accent : _danger).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (isOnline ? _accent : _danger).withOpacity(0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: isOnline ? _accent : _danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      data.status.toUpperCase(),
                      style: TextStyle(
                        color: isOnline ? _accent : _danger,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _infoRow('Device', data.device),
        ],
      ),
    );
  }

  // ── Network Card ───────────────────────────────────────────────────────────
  Widget _buildNetworkCard(PiDeviceData data) {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(Icons.wifi_rounded, 'Network', _accentBlue),
          const SizedBox(height: 12),
          // IP Address — large display
          _bigInfoTile(
            icon: Icons.lan_rounded,
            label: 'IP Address',
            value: data.ip,
            color: _accent,
          ),
          const SizedBox(height: 12),
          const Divider(color: _border, height: 1),
          const SizedBox(height: 12),
          // WiFi Name
          _bigInfoTile(
            icon: Icons.wifi_rounded,
            label: 'Wi-Fi Network',
            value: data.wifiName,
            color: _accentBlue,
          ),
        ],
      ),
    );
  }

  // ── Timestamp row ──────────────────────────────────────────────────────────
  Widget _buildTimestampRow(PiDeviceData data) {
    final time = data.receivedAt;
    final formatted =
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';

    return Row(
      children: [
        const Icon(Icons.update_rounded, color: _textSecondary, size: 14),
        const SizedBox(width: 6),
        Text(
          'Cập nhật lần cuối: $formatted',
          style: const TextStyle(color: _textSecondary, fontSize: 12),
        ),
      ],
    );
  }

  // ── Log Panel ──────────────────────────────────────────────────────────────
  Widget _buildLogPanel() {
    if (!_showLogs) return const SizedBox.shrink();
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(Icons.terminal_rounded, 'Logs', _warn),
          const SizedBox(height: 8),
          Container(
            height: 200,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _logs.isEmpty
                ? const Center(
              child: Text('No logs yet.',
                  style: TextStyle(color: _textSecondary, fontSize: 12)),
            )
                : ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _logs.length,
              itemBuilder: (_, i) => Text(
                _logs[i],
                style: const TextStyle(
                  color: Color(0xFF7EC8A4),
                  fontSize: 11,
                  fontFamily: 'monospace',
                  height: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Snackbar ───────────────────────────────────────────────────────────────
  void _showSentSnackbar() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: const [
            Icon(Icons.check_circle_rounded, color: Colors.black, size: 18),
            SizedBox(width: 8),
            Flexible(
              child: Text('"ok" đã được gửi đến pi/callback',
                  style: TextStyle(color: Colors.black, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        backgroundColor: _accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ─── Shared Widgets ────────────────────────────────────────────────────────

  Widget _glassCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: child,
    );
  }

  Widget _sectionHeader(IconData icon, String title, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value, {bool truncate = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(color: _textSecondary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: _textPrimary,
                fontSize: 13,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigInfoTile({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style:
                const TextStyle(color: _textSecondary, fontSize: 11),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
        // Copy button
        IconButton(
          icon: const Icon(Icons.copy_rounded, size: 16),
          color: _textSecondary,
          tooltip: 'Sao chép',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Đã sao chép: $value'),
                duration: const Duration(seconds: 1),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _divider() =>
      const Divider(color: _border, height: 12, thickness: 0.5);
}