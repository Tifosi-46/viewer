import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

void main() => runApp(const PcViewerApp());

class PcViewerApp extends StatelessWidget {
  const PcViewerApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PC Viewer',
      home: const ViewerPage(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class ViewerPage extends StatefulWidget {
  const ViewerPage({super.key});
  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  static const int port = 9000;

  ServerSocket? _server;
  Uint8List? _frame; // 最新一帧 JPEG
  String _status = '正在启动服务...';
  String _localIp = '获取中...';
  int _frameCount = 0;
  double _fps = 0;
  DateTime _lastFpsCheck = DateTime.now();

  @override
  void initState() {
    super.initState();
    _showLocalIp();
    _startServer();
  }

  /// 获取本机局域网 IPv4（无需插件，纯 dart:io）
  Future<void> _showLocalIp() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final ips = interfaces
        .expand((i) => i.addresses)
        .where((a) => !a.isLoopback)
        .map((a) => a.address)
        .toList();
    setState(() => _localIp = ips.isNotEmpty ? ips.join('  /  ') : '未找到');
  }

  /// 启动 TCP Server，协议：[4字节大端长度][JPEG数据] 循环
  Future<void> _startServer() async {
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    setState(() => _status = '监听端口 $port，等待手机连接...');

    _server!.listen((Socket client) {
      setState(() => _status = '手机已连接: ${client.remoteAddress.address}');

      List<int> buffer = [];
      int expectedLen = 0;

      client.listen(
        (Uint8List data) {
          buffer.addAll(data);
          // 循环解包（一次可能收到多帧或半帧）
          while (true) {
            if (expectedLen == 0) {
              if (buffer.length < 4) break;
              expectedLen =
                  (buffer[0] << 24) |
                  (buffer[1] << 16) |
                  (buffer[2] << 8) |
                  buffer[3];
              buffer = buffer.sublist(4);
            }
            if (buffer.length < expectedLen) break;

            // 取出一帧完整 JPEG
            final frame = Uint8List.fromList(buffer.sublist(0, expectedLen));
            buffer = buffer.sublist(expectedLen);
            expectedLen = 0;

            _frameCount++;
            _updateFps();
            setState(() => _frame = frame);
          }
        },
        onDone: () => setState(() => _status = '手机已断开，等待重连...'),
        onError: (_) => setState(() => _status = '连接出错，等待重连...'),
      );
    });
  }

  void _updateFps() {
    final now = DateTime.now();
    final diff = now.difference(_lastFpsCheck).inMilliseconds;
    if (diff >= 1000) {
      _fps = _frameCount * 1000 / diff;
      _frameCount = 0;
      _lastFpsCheck = now;
    }
  }

  @override
  void dispose() {
    _server?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Flutter 手机画面接收端'),
        backgroundColor: Colors.grey[900],
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // 状态栏：显示本机IP + 连接状态 + FPS
          Container(
            width: double.infinity,
            color: Colors.grey[850],
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本机IP: $_localIp  (手机需填此IP)',
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 16,
                  ),
                ),
                Text(
                  '状态: $_status',
                  style: const TextStyle(color: Colors.white),
                ),
                Text(
                  '帧率: ${_fps.toStringAsFixed(1)} fps',
                  style: const TextStyle(color: Colors.amber),
                ),
              ],
            ),
          ),
          // 画面区域
          Expanded(
            child: _frame != null
                ? Image.memory(
                    _frame!,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ) // 防止刷新时闪白
                : const Center(
                    child: Text(
                      '等待手机画面...',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
