// 私有化：管理后台登录 + 设备列表页（点击设备直接发起远控）
import 'package:flutter/material.dart';

import '../../common.dart';
import '../../common/management_api.dart';

class DeviceListPage extends StatefulWidget {
  const DeviceListPage({Key? key}) : super(key: key);

  @override
  State<DeviceListPage> createState() => _DeviceListPageState();
}

class _DeviceListPageState extends State<DeviceListPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _search = TextEditingController();
  List<ManagementDevice> _devices = [];
  String? _error;
  bool _loading = false;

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
      body: ManagementApi.isLoggedIn ? _buildList() : _buildLogin(),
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
