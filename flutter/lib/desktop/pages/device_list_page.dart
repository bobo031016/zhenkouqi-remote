// 私有化：激活入网 + 无人值守 + 管理后台登录/设备列表页
import 'dart:io';

import 'package:flutter/material.dart';

import '../../common.dart';
import '../../common/management_api.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';

class DeviceListPage extends StatefulWidget {
  const DeviceListPage({Key? key}) : super(key: key);

  @override
  State<DeviceListPage> createState() => _DeviceListPageState();
}

class _DeviceListPageState extends State<DeviceListPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _search = TextEditingController();
  final _code = TextEditingController();
  final _devName = TextEditingController(text: Platform.localHostname);
  final _fixedPass = TextEditingController();
  List<ManagementDevice> _devices = [];
  String? _error;
  String? _msg;
  bool _loading = false;
  bool _enrolled = false;
  bool _unattendedOn = false;

  @override
  void initState() {
    super.initState();
    _enrolled = ManagementApi.isEnrolled;
    _unattendedOn =
        bind.mainGetOptionSync(key: kOptionApproveMode) == 'password' &&
            bind.mainGetOptionSync(key: kOptionVerificationMethod) ==
                'use-permanent-password';
    if (ManagementApi.isLoggedIn) _refresh();
  }

  Future<void> _activate() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _msg = '请输入激活码（在管理后台生成入网码）');
      return;
    }
    setState(() {
      _loading = true;
      _msg = null;
    });
    try {
      final myId = await bind.mainGetMyId();
      final err = await ManagementApi.enroll(
        code: code,
        rustdeskId: myId,
        name: _devName.text.trim().isEmpty
            ? Platform.localHostname
            : _devName.text.trim(),
        unattended: _unattendedOn,
      );
      setState(() {
        _enrolled = err == null || ManagementApi.isEnrolled;
        _msg = err ?? '激活成功，本机已加入后台设备列表';
      });
      if (err == null && ManagementApi.isLoggedIn) await _refresh();
    } catch (e) {
      setState(() => _msg = '激活失败，连不上管理后台：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleUnattended(bool on) async {
    if (on) {
      final pass = _fixedPass.text.trim();
      if (pass.isEmpty) {
        setState(() => _msg = '请先设置固定密码，再开启无人值守');
        return;
      }
      final ok = await bind.mainSetPermanentPasswordWithResult(password: pass);
      if (!ok) {
        setState(() => _msg = '固定密码设置失败，请换一个更复杂的密码');
        return;
      }
      await bind.mainSetOption(key: kOptionApproveMode, value: 'password');
      await bind.mainSetOption(
          key: kOptionVerificationMethod, value: 'use-permanent-password');
      // 受控端不显示控制弹窗（连接管理窗口隐藏）
      await bind.mainSetOption(
          key: 'allow-hide-cm', value: bool2option('allow-hide-cm', true));
    } else {
      await bind.mainSetOption(key: kOptionApproveMode, value: 'click');
      await bind.mainSetOption(
          key: 'allow-hide-cm', value: bool2option('allow-hide-cm', false));
    }
    await ManagementApi.setUnattended(on);
    setState(() {
      _unattendedOn = on;
      _msg = on ? '无人值守已开启：对方用 ID + 固定密码直接连接，本机不弹确认窗' : '无人值守已关闭';
    });
  }

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final err = await ManagementApi.login(_user.text.trim(), _pass.text);
      if (err != null) {
        setState(() => _error = err);
      } else {
        await _refresh();
      }
    } catch (e) {
      setState(() => _error = '连不上管理后台：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final list = await ManagementApi.devices(search: _search.text.trim());
      setState(() {
        _devices = list;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设备列表')),
      body: Column(children: [
        _buildActivation(),
        const Divider(height: 1),
        _buildUnattended(),
        const Divider(height: 1),
        if (_msg != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Align(
                alignment: Alignment.centerLeft, child: Text(_msg!)),
          ),
        Expanded(
            child: ManagementApi.isLoggedIn ? _buildList() : _buildLogin()),
      ]),
    );
  }

  Widget _buildActivation() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('激活入网', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          if (_enrolled)
            const Chip(
                label: Text('已入网'),
                avatar: Icon(Icons.check_circle, size: 16, color: Colors.green),
                visualDensity: VisualDensity.compact),
        ]),
        const SizedBox(height: 4),
        const Text('输入管理后台生成的激活码，本机即登记进后台设备列表并上报在线状态。',
            style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
                controller: _code,
                decoration: const InputDecoration(
                    labelText: '激活码', border: OutlineInputBorder())),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
                controller: _devName,
                decoration: const InputDecoration(
                    labelText: '设备名称', border: OutlineInputBorder())),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
              onPressed: _loading ? null : _activate,
              child: Text(_enrolled ? '重新激活' : '激活')),
        ]),
      ]),
    );
  }

  Widget _buildUnattended() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('无人值守', style: TextStyle(fontSize: 16))),
          Switch(
              value: _unattendedOn,
              onChanged: _loading ? null : _toggleUnattended),
        ]),
        const Text(
            '开启后对方用 ID + 固定密码直接连接，本机不弹确认窗。建议同时点主界面「安装」装为系统服务，实现开机自启。',
            style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 8),
        TextField(
            controller: _fixedPass,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: '固定密码（开启无人值守时设置）',
                border: OutlineInputBorder())),
      ]),
    );
  }

  Widget _buildLogin() {
    return Center(
      child: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('登录管理后台', style: TextStyle(fontSize: 20)),
          const SizedBox(height: 16),
          TextField(
              controller: _user,
              decoration: const InputDecoration(labelText: '账号')),
          TextField(
              controller: _pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: '密码'),
              onSubmitted: (_) => _login()),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 16),
          ElevatedButton(
              onPressed: _loading ? null : _login,
              child: Text(_loading ? '登录中…' : '登录')),
        ]),
      ),
    );
  }

  Widget _buildList() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                  hintText: '搜设备名 / ID / 客户', prefixIcon: Icon(Icons.search)),
              onSubmitted: (_) => _refresh(),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ]),
      ),
      if (_error != null)
        Text(_error!, style: const TextStyle(color: Colors.red)),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _devices.isEmpty
                ? const Center(child: Text('暂无设备，先在管理后台生成入网码给客户设备注册'))
                : ListView.builder(
                    itemCount: _devices.length,
                    itemBuilder: (context, i) {
                      final d = _devices[i];
                      return ListTile(
                        leading: Icon(Icons.circle,
                            size: 12,
                            color: d.online ? Colors.green : Colors.grey),
                        title: Text(d.name),
                        subtitle: Text(
                            'ID ${d.rustdeskId} · ${d.platform}'
                            '${d.groupName != null ? ' · ${d.groupName}' : ''}'
                            '${d.owner != null && d.owner!.isNotEmpty ? ' · ${d.owner}' : ''}'
                            '${d.unattended ? ' · 无人值守' : ''}'),
                        trailing: ElevatedButton(
                          onPressed: d.online
                              ? () async {
                                  await ManagementApi.logConnect(d.rustdeskId);
                                  if (mounted) connect(context, d.rustdeskId);
                                }
                              : null,
                          child: const Text('连接'),
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }
}
