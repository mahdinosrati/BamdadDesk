import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'theme.dart';

class BamdadManagementCard extends StatefulWidget {
  const BamdadManagementCard({super.key});
  @override
  State<BamdadManagementCard> createState() => _BamdadManagementCardState();
}

class _BamdadManagementCardState extends State<BamdadManagementCard> {
  Timer? _timer;
  Map<String, dynamic> _status = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!bamdadEnabled) return;
    try {
      final status = jsonDecode(await bind.mainBamdadManagementStatus())
          as Map<String, dynamic>;
      if (mounted) setState(() => _status = status);
    } catch (error) {
      debugPrint('BamdadDesk management status unavailable: $error');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _install(bool persian, String version) async {
    final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(
                  persian ? 'به‌روزرسانی BamdadDesk' : 'Update BamdadDesk'),
              content: Text(persian
                  ? 'نسخهٔ $version بررسی شده است. برنامهٔ نصب باز شود؟ نصب ممکن است اتصال ریموت را قطع کند.'
                  : 'Version $version has been verified. Open the installer? Installation may interrupt remote connections.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(persian ? 'انصراف' : 'Cancel')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(
                        persian ? 'باز کردن نصب‌کننده' : 'Open installer')),
              ],
            ));
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final error = await bind.mainBamdadInstallUpdate(version: version);
      if (error.isNotEmpty && mounted) {
        await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
                  title: Text(
                      persian ? 'به‌روزرسانی انجام نشد' : 'Update unavailable'),
                  content: Text(error),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('OK'))
                  ],
                ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!bamdadEnabled || _status['managed'] != true) {
      return const SizedBox.shrink();
    }
    final persian = Directionality.of(context) == TextDirection.rtl;
    final update = _status['update'] as String?;
    return Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.verified_user_outlined,
                size: 16, color: Color(0xFF00B9C4)),
            const SizedBox(width: 7),
            Expanded(
                child: Text(persian ? 'مدیریت سازمان' : 'Organization managed',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600)))
          ]),
          const SizedBox(height: 5),
          Text(
              persian
                  ? 'سیاست ذخیره‌شده: ${_status['revision']}'
                  : 'Cached policy: ${_status['revision']}',
              style: const TextStyle(fontSize: 10)),
          if (update != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                    onPressed: _busy ? null : () => _install(persian, update),
                    child: Text(
                        persian ? 'به‌روزرسانی $update' : 'Update $update',
                        style: const TextStyle(fontSize: 11)))),
        ]));
  }
}
