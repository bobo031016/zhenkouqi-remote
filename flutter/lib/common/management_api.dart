// 私有化管理后台 API 客户端（自研后台：账号 / 设备列表 / 入网码 / 心跳 / 审计）
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/platform_model.dart';

/// 管理后台地址（部署在自有云服务器）
const String kManagementBaseUrl = 'http://175.178.127.16:52110';

class ManagementDevice {
  final int id;
  final String rustdeskId;
  final String name;
  final String platform;
  final String? groupName;
  final String? owner;
  final bool online;
  final bool unattended;
  final int lastSeen;

  ManagementDevice.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        rustdeskId = '${j['rustdesk_id']}',
        name = (j['name'] ?? '') as String,
        platform = (j['platform'] ?? '') as String,
        groupName = j['group_name'] as String?,
        owner = j['owner'] as String?,
        online = j['online'] == true,
        unattended = j['unattended'] == 1,
        lastSeen = (j['last_seen'] ?? 0) as int;
}

class ManagementApi {
  static String? _token;
  static String? _deviceToken;
  static Timer? _heartbeatTimer;
  static bool _unattended = false;

  static const _kTokenKey = 'zkq-mgmt-token';
  static const _kDeviceTokenKey = 'zkq-device-token';
  static const _kUnattendedKey = 'zkq-unattended';

  static bool get isLoggedIn {
    _token ??= _stored(_kTokenKey);
    return _token != null;
  }

  /// 是否已激活入网（本机已登记进后台设备列表）
  static bool get isEnrolled {
    _deviceToken ??= _stored(_kDeviceTokenKey);
    return _deviceToken != null;
  }

  static bool get unattended =>
      _unattended || bind.mainGetLocalOption(key: _kUnattendedKey) == 'Y';

  static String? _stored(String key) {
    final v = bind.mainGetLocalOption(key: key);
    return v.isEmpty ? null : v;
  }

  static Future<String?> login(String username, String password) async {
    final r = await http.post(Uri.parse('$kManagementBaseUrl/api/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': username, 'password': password}));
    final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode != 200) return d['error']?.toString() ?? '登录失败';
    _token = d['token'] as String;
    await bind.mainSetLocalOption(key: _kTokenKey, value: _token!);
    return null; // null = 成功
  }

  static Future<List<ManagementDevice>> devices({String search = ''}) async {
    final r = await http.get(
        Uri.parse('$kManagementBaseUrl/api/devices?search=${Uri.encodeComponent(search)}'),
        headers: {'Authorization': 'Bearer $_token'});
    if (r.statusCode != 200) throw Exception('拉取设备列表失败 (${r.statusCode})');
    final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return (d['devices'] as List)
        .map((e) => ManagementDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// 发起连接前写审计（谁、何时、连了哪台）
  static Future<void> logConnect(String rustdeskId) async {
    try {
      await http.post(Uri.parse('$kManagementBaseUrl/api/connect-log'),
          headers: {
            'Authorization': 'Bearer $_token',
            'Content-Type': 'application/json'
          },
          body: jsonEncode({'rustdesk_id': rustdeskId}));
    } catch (_) {}
  }

  /// 被控端首次运行：凭入网码注册进设备列表，并开始心跳
  static Future<String?> enroll({
    required String code,
    required String rustdeskId,
    required String name,
    bool unattended = false,
  }) async {
    final r = await http.post(
        Uri.parse('$kManagementBaseUrl/api/devices/enroll'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code': code,
          'rustdesk_id': rustdeskId,
          'name': name,
          'platform': Platform.isWindows
              ? 'Windows'
              : Platform.isAndroid
                  ? 'Android'
                  : Platform.isIOS
                      ? 'iOS'
                      : Platform.operatingSystem,
          'os_version': Platform.operatingSystemVersion,
          'unattended': unattended,
        }));
    final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode != 200) return d['error']?.toString() ?? '注册失败';
    _deviceToken = d['device_token'] as String;
    await bind.mainSetLocalOption(key: _kDeviceTokenKey, value: _deviceToken!);
    await setUnattended(unattended, restartHeartbeat: false);
    startHeartbeat();
    return null;
  }

  /// 设置无人值守标记（持久化并随心跳上报后台）
  static Future<void> setUnattended(bool value,
      {bool restartHeartbeat = true}) async {
    _unattended = value;
    await bind.mainSetLocalOption(
        key: _kUnattendedKey, value: value ? 'Y' : 'N');
    if (restartHeartbeat && isEnrolled) startHeartbeat();
  }

  /// 客户端启动时调用：已激活入网则自动开始心跳
  static void maybeStartHeartbeat() {
    if (isEnrolled) startHeartbeat();
  }

  static void startHeartbeat() {
    _heartbeatTimer?.cancel();
    Future<void> beat() async {
      if (_deviceToken == null) return;
      try {
        await http.post(Uri.parse('$kManagementBaseUrl/api/devices/heartbeat'),
            headers: {
              'X-Device-Token': _deviceToken!,
              'Content-Type': 'application/json'
            },
            body: jsonEncode({'unattended': unattended}));
      } catch (_) {}
    }

    beat();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) => beat());
  }
}
