import 'package:flutter/material.dart';
import '../robot.dart';

enum PasswordChangeResult { changed, savedLoginNotCleared, expired }

class PasswordDialog extends StatefulWidget {
  const PasswordDialog({super.key, required this.robot, required this.account});
  final RobotSdk robot;
  final String account;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirmation = TextEditingController();
  final _visible = <TextEditingController>{};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final input in [_current, _next, _confirmation]) {
      input.clear();
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
      _visible.clear();
    });
    try {
      final cleared = await widget.robot.changePassword(
        _current.text,
        _next.text,
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        cleared
            ? PasswordChangeResult.changed
            : PasswordChangeResult.savedLoginNotCleared,
      );
    } catch (error) {
      if (!mounted) return;
      if (error is RobotException && error.expired) {
        Navigator.pop(context, PasswordChangeResult.expired);
        return;
      }
      setState(() {
        _saving = false;
        _error = error is RobotException ? error.message : '未能确认修改结果，请检查网络';
        if (_error == '当前密码不正确') _current.clear();
      });
    }
  }

  Widget _field(
    TextEditingController input,
    String label,
    String? Function(String) validate,
  ) {
    final visible = _visible.contains(input);
    final last = input == _confirmation;
    return TextFormField(
      controller: input,
      key: ValueKey(label),
      enabled: !_saving,
      obscureText: !visible,
      keyboardType: TextInputType.visiblePassword,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _submit() : null,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      validator: (text) => validate(text ?? ''),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        errorMaxLines: 2,
        suffixIcon: IconButton(
          tooltip: visible ? '隐藏$label' : '显示$label',
          onPressed: _saving
              ? null
              : () => setState(() {
                  if (!_visible.remove(input)) _visible.add(input);
                }),
          icon: Icon(
            visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        title: const Text('更改密码'),
        content: SizedBox(
          width: 400,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.account.isNotEmpty)
                  Text(
                    widget.account,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 4),
                const Text('新密码为 6～64 位。修改成功后，请用新密码重新登录。'),
                const SizedBox(height: 18),
                _field(_current, '当前密码', (v) => v.isEmpty ? '请输入当前密码' : null),
                const SizedBox(height: 16),
                _field(_next, '新密码', (v) {
                  if (v.trim().isEmpty || v.length < 6 || v.length > 64)
                    return '请输入 6～64 位新密码';
                  if (v == _current.text) return '新密码不能与当前密码相同';
                  return null;
                }),
                const SizedBox(height: 16),
                _field(
                  _confirmation,
                  '确认新密码',
                  (v) => v.isEmpty
                      ? '请再次输入新密码'
                      : v == _next.text
                      ? null
                      : '两次输入的新密码不一致',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? '正在修改…' : '确认修改'),
          ),
        ],
      ),
    );
  }
}
