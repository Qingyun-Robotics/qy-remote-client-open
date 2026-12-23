import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../branding.dart';
import '../robot.dart';
import 'patrol_dog_render.dart';
import 'desktop_style.dart';

const _background = consoleBlack;
const _field = consoleSurface;
const _border = consoleBorder;
const _primary = consoleTeal;
const _text = consoleText;
const _muted = consoleMuted;

class LoginView extends StatefulWidget {
  const LoginView({
    super.key,
    required this.robot,
    required this.onSignedIn,
    this.cloudVerification = false,
    this.fixedAccount,
  });
  final bool cloudVerification;
  final String? fixedAccount;

  final RobotSdk robot;
  final ValueChanged<String> onSignedIn;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;
  String? _savedAccount;
  bool _remember = false, _useSaved = false, _clearing = false;
  bool _edited = false, _readFailed = false;
  bool get _phone => widget.robot.isPhoneConsole;
  bool get _canSave => !widget.robot.demo && widget.robot.canRememberLogin;
  bool get _busy => _loading || _clearing;

  @override
  void initState() {
    super.initState();
    _account.text = widget.fixedAccount ?? '';
    if (_canSave) unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final account = await widget.robot.rememberedAccount();
      if (!mounted ||
          account == null ||
          _busy ||
          (widget.fixedAccount != null && account != widget.fixedAccount))
        return;
      setState(() {
        _savedAccount = account;
        // Never replace input that arrived while the keychain was opening.
        if (_edited) return;
        _account.text = account;
        _remember = _useSaved = true;
      });
    } catch (_) {
      if (!mounted || _busy) return;
      setState(() {
        _readFailed = true;
        _error = _phone ? '无法读取本机安全存储，请手动输入账号和密码' : '无法读取本机钥匙串，请手动输入账号和密码';
      });
    }
  }

  Future<void> _clearSaved({bool clearAccount = true}) async {
    if (_busy) return;
    setState(() {
      _edited = _clearing = true;
      _error = null;
    });
    try {
      await widget.robot.forgetLogin();
      if (!mounted) return;
      setState(() {
        if (widget.fixedAccount == null &&
            clearAccount &&
            _account.text.trim() == _savedAccount) {
          _account.clear();
          _password.clear();
        }
        _savedAccount = null;
        _useSaved = _remember = _readFailed = false;
        _obscurePassword = true;
      });
    } catch (_) {
      if (mounted) setState(() => _error = '未能清除已保存的登录信息，请重试');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  void _toggleRemember(bool? value) {
    if (_busy) return;
    if (value != true &&
        _savedAccount != null &&
        _account.text.trim() == _savedAccount) {
      unawaited(_clearSaved(clearAccount: false));
      return;
    }
    setState(() {
      _edited = true;
      _remember = value == true;
      if (!_remember) _useSaved = false;
    });
  }

  @override
  void dispose() {
    _account.dispose();
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) return;
    final demo = widget.robot.demo;
    final account = demo ? 'demo' : _account.text.trim();
    final remember = _canSave && _remember;
    final reuse =
        remember &&
        _useSaved &&
        account == _savedAccount &&
        _password.text.isEmpty;
    if (!demo && (account.isEmpty || !reuse && _password.text.isEmpty)) {
      setState(() => _error = '请输入账号和密码');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _edited = true;
      _loading = true;
      _obscurePassword = true;
      _error = null;
    });
    try {
      if (remember) {
        final request = widget.robot.loginRemembering(
          account,
          reuse ? null : _password.text,
        );
        _password.clear();
        final saved = await request;
        if (mounted && !saved) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _phone ? '已登录，本机未能保存登录信息' : '已登录，但未能将账号和密码保存到本机钥匙串',
              ),
            ),
          );
        }
      } else {
        final request = widget.robot.login(account, demo ? '' : _password.text);
        _password.clear();
        await request;
      }
    } catch (error) {
      if (!mounted) return;
      _password.clear();
      setState(() {
        _loading = false;
        final network =
            error is RobotException &&
            const {'网络请求失败，请检查网络连接', '网络请求超时'}.contains(error.message);
        if (reuse && !network) _useSaved = false;
        // 仅展示面向用户的提示，避免输出未处理的异常详情。
        _error = switch (error) {
          RobotException(message: '账号或密码错误' || '请检查账号和密码') => '账号或密码错误',
          RobotException(
            message: '无法读取本机钥匙串，请手动输入账号和密码' ||
                '无法读取本机安全存储，请手动输入账号和密码' ||
                '请重新输入账号和密码',
          ) =>
            '无法使用已保存的密码，请重新输入',
          RobotException(message: '网络请求失败，请检查网络连接' || '网络请求超时') =>
            '连接失败，请检查网络后重试',
          _ => '登录失败，请重试',
        };
      });
      return;
    }
    if (mounted) widget.onSignedIn(account);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cloudVerification) {
      return PopScope<String>(
        canPop: !_busy,
        child: Theme(
          data: consoleTheme,
          child: Dialog(
            backgroundColor: consoleSurface,
            child: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: _buildForm(compact: true),
              ),
            ),
          ),
        ),
      );
    }
    if (widget.robot.consoleLayout) return _desktopLogin();
    // 使用完整窗口尺寸，防止软键盘弹起后切换布局导致输入框丢失焦点。
    final windowSize = MediaQuery.sizeOf(context);
    // Scaffold 会消费底部键盘高度，在构建它之前读取键盘状态。
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final tablet = windowSize.width >= 900 && windowSize.height >= 500;
    final landscape =
        windowSize.width >= 620 && windowSize.width > windowSize.height;
    final split = tablet || landscape;
    final compact = landscape && !tablet;
    final form = _buildForm(compact: compact);
    final formPane = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tablet ? 40 : 20,
        vertical: compact ? 10 : 22,
      ),
      child: Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 408),
          child: form,
        ),
      ),
    );
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            const brand = Row(
              children: [
                Icon(Icons.control_camera_rounded, color: _primary, size: 23),
                SizedBox(width: 9),
                Text(
                  appDisplayName,
                  style: TextStyle(
                    color: _text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            );
            final hero = ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: const PatrolDogRender(),
            );
            final formScroll = _KeyboardAwareViewport(
              maxWidth: split ? 560 : 500,
              padding: EdgeInsets.zero,
              child: formPane,
            );
            return Column(
              key: Key(
                tablet
                    ? 'login-layout-tablet'
                    : landscape
                    ? 'login-layout-landscape'
                    : 'login-layout-mobile',
              ),
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tablet ? 36 : 20,
                    vertical: compact || keyboardVisible ? 6 : 14,
                  ),
                  child: brand,
                ),
                Expanded(
                  child: split
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 54,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  tablet ? 20 : 10,
                                  0,
                                  0,
                                  tablet ? 20 : 10,
                                ),
                                child: hero,
                              ),
                            ),
                            Expanded(flex: 46, child: formScroll),
                          ],
                        )
                      : _KeyboardAwareViewport(
                          maxWidth: 500,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Visibility(
                                visible: !keyboardVisible,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: SizedBox(
                                    height: (viewport.maxHeight * .33)
                                        .clamp(125.0, 300.0)
                                        .toDouble(),
                                    child: hero,
                                  ),
                                ),
                              ),
                              formPane,
                            ],
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _desktopLogin() {
    return Theme(
      data: consoleTheme,
      child: Scaffold(
        backgroundColor: consoleBlack,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= (_phone ? 570 : 820);
              final compact = box.maxHeight < 720 || box.maxWidth < 1150;
              final width = math.min(
                542.0,
                wide
                    ? (_phone
                          ? math.max(300.0, box.maxWidth * .415)
                          : math.max(364.0, box.maxWidth * .345))
                    : box.maxWidth - 32,
              );
              final edge = wide
                  ? box.maxWidth * .041
                  : (box.maxWidth - width) / 2;
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (wide)
                    PatrolDogRender(
                      key: const Key('desktop-login-cover'),
                      formLeft: box.maxWidth - width - edge,
                    ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: edge,
                    width: width,
                    child: Center(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.symmetric(
                          vertical: _phone ? 6 : 16,
                        ),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: _phone
                                ? 18
                                : compact
                                ? 24
                                : 38,
                            vertical: _phone
                                ? 14
                                : compact
                                ? 24
                                : 38,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xcc0f141a),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0x3cdee5ee)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x22000000),
                                blurRadius: 24,
                                offset: Offset(0, 20),
                              ),
                            ],
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: _buildForm(compact: compact),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  InputDecoration _desktopField(String hint, IconData icon, [Widget? suffix]) =>
      InputDecoration(
        hintText: hint,
        fillColor: const Color(0xf21d2229),
        prefixIcon: Icon(icon, size: 24),
        prefixIconConstraints: const BoxConstraints(minWidth: 54),
        suffixIcon: suffix,
        isDense: _phone,
        contentPadding: EdgeInsets.symmetric(
          vertical: _phone ? 10 : 17,
          horizontal: 16,
        ),
      );

  Widget _buildForm({required bool compact}) {
    final desk = widget.robot.consoleLayout;
    final ink = desk ? Colors.white : _text;
    final primary = desk ? consoleTeal : _primary;
    final demo = widget.robot.demo;
    final suffix = _useSaved
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                '已保存',
                style: TextStyle(
                  color: desk ? Colors.white : _primary,
                  fontSize: desk ? 14 : 12,
                ),
              ),
            ),
          )
        : IconButton(
            tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
            onPressed: _busy
                ? null
                : () => setState(() => _obscurePassword = !_obscurePassword),
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: desk ? Colors.white70 : _muted,
              size: 20,
            ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          demo
              ? '离线演示'
              : widget.cloudVerification
              ? '验证云端账号'
              : '账号登录',
          style: TextStyle(
            color: ink,
            fontSize: _phone
                ? 21
                : compact
                ? 26
                : desk
                ? 38
                : 34,
            fontWeight: FontWeight.w800,
          ),
        ),
        SizedBox(
          height: _phone
              ? 9
              : compact
              ? 14
              : desk
              ? 26
              : 20,
        ),
        if (_error != null)
          Container(
            key: const Key('login-error'),
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xff402427),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xff995452)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xffffa199),
                  size: 17,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xffffafa7),
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (desk && !demo && !_phone) ...[
          const Text('账号', style: TextStyle(fontSize: 15)),
          const SizedBox(height: 5),
        ],
        if (demo)
          const _DemoField(
            label: '账号',
            value: '演示账号',
            icon: Icons.person_outline_rounded,
          )
        else
          TextField(
            key: const Key('login-account'),
            controller: _account,
            readOnly: widget.fixedAccount != null,
            onChanged: !_canSave
                ? null
                : (value) {
                    _edited = true;
                    if (_savedAccount == null || value.trim() == _savedAccount)
                      return;
                    setState(() {
                      _useSaved = _remember = false;
                      _obscurePassword = true;
                      _password.clear();
                    });
                  },
            style: TextStyle(
              color: ink,
              fontSize: _phone
                  ? 14
                  : desk
                  ? 17
                  : 15,
            ),
            cursorColor: primary,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            textInputAction: TextInputAction.next,
            decoration: desk
                ? _desktopField('请输入账号', Icons.person_outline_rounded)
                : _fieldDecoration(
                    label: '账号',
                    hint: '请输入账号',
                    icon: Icons.person_outline_rounded,
                  ),
          ),
        SizedBox(
          height: compact
              ? 11
              : desk
              ? 20
              : 14,
        ),
        if (desk && !demo && !_phone) ...[
          const Text('密码', style: TextStyle(fontSize: 15)),
          const SizedBox(height: 5),
        ],
        if (demo)
          const _DemoField(
            label: '密码',
            value: '无需密码',
            icon: Icons.lock_outline_rounded,
            suffix: Icon(
              Icons.visibility_off_outlined,
              color: _muted,
              size: 20,
            ),
          )
        else
          TextField(
            key: const Key('login-password'),
            controller: _password,
            onChanged: !_canSave
                ? null
                : (_) {
                    _edited = true;
                    if (_useSaved) setState(() => _useSaved = false);
                  },
            style: TextStyle(
              color: ink,
              fontSize: _phone
                  ? 14
                  : desk
                  ? 17
                  : 15,
            ),
            cursorColor: primary,
            obscureText: _obscurePassword,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _login(),
            decoration: desk
                ? _desktopField(
                    _useSaved ? '••••••••' : '请输入密码',
                    Icons.lock_outline_rounded,
                    suffix,
                  )
                : _fieldDecoration(
                    label: '密码',
                    hint: _useSaved ? '••••••••' : '请输入密码',
                    saved: _useSaved,
                    icon: Icons.lock_outline_rounded,
                    suffix: suffix,
                  ),
          ),
        if (_canSave) ...[
          SizedBox(height: desk && !_phone ? 10 : 4),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  key: const Key('remember-login'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: primary,
                  checkColor: Colors.white,
                  dense: true,
                  value: _remember,
                  onChanged: _busy ? null : _toggleRemember,
                  title: Text(
                    '记住账号和密码',
                    style: TextStyle(
                      color: ink,
                      fontSize: desk && !_phone ? 15 : 13,
                    ),
                  ),
                ),
              ),
              if (_savedAccount != null || _readFailed)
                TextButton(
                  key: const Key('clear-login'),
                  onPressed: _busy ? null : () => _clearSaved(),
                  style: TextButton.styleFrom(
                    foregroundColor: desk ? consoleAccent : _primary,
                  ),
                  child: Text(_clearing ? '清除中…' : '清除记录'),
                ),
            ],
          ),
          SizedBox(height: desk && !_phone ? 14 : 6),
        ] else
          SizedBox(height: compact ? 14 : 18),
        SizedBox(
          width: double.infinity,
          height: _phone
              ? 46
              : desk && !compact
              ? 60
              : 50,
          child: ElevatedButton(
            key: const Key('login-submit'),
            onPressed: _busy ? null : _login,
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: primary,
              disabledBackgroundColor: _primary.withValues(alpha: 0.4),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(32),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_loading) ...[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Text(
                  _loading
                      ? '正在连接...'
                      : demo
                      ? '体验演示'
                      : widget.cloudVerification
                      ? '连接云端'
                      : '进入设备监控',
                  style: TextStyle(
                    fontSize: _phone
                        ? 15
                        : desk
                        ? 18
                        : 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (!_loading) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ],
            ),
          ),
        ),
        if (widget.cloudVerification) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('取消，保留局域网模式'),
            ),
          ),
        ] else if (!widget.robot.consoleLayout) ...[
          SizedBox(height: compact ? 10 : 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.shield_outlined, color: _muted, size: 14),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  demo
                      ? '仅使用模拟设备，无需真实账号和密码'
                      : _canSave && _remember
                      ? '登录成功后保存在本机钥匙串中，下次自动填入'
                      : '账号由管理员创建，并分配可控制的设备',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// 演示模式只保留表单外观，不创建输入框或请求自动填充。
class _DemoField extends StatelessWidget {
  const _DemoField({
    required this.label,
    required this.value,
    required this.icon,
    this.suffix,
  });
  final String label;
  final String value;
  final IconData icon;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: _fieldDecoration(
        label: label,
        hint: '',
        icon: icon,
        suffix: suffix,
      ),
      child: Text(value, style: const TextStyle(color: _muted, fontSize: 15)),
    );
  }
}

class _KeyboardAwareViewport extends StatelessWidget {
  const _KeyboardAwareViewport({
    required this.padding,
    required this.maxWidth,
    required this.child,
  });

  final EdgeInsets padding;
  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, viewport) {
        final minContentHeight = math.max(
          0.0,
          viewport.maxHeight - padding.vertical,
        );
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minContentHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

InputDecoration _fieldDecoration({
  required String label,
  required String hint,
  required IconData icon,
  Widget? suffix,
  bool saved = false,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    labelText: label,
    floatingLabelBehavior: saved
        ? FloatingLabelBehavior.always
        : FloatingLabelBehavior.auto,
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xffaaaab0), fontSize: 14),
    labelStyle: const TextStyle(color: _muted, fontSize: 13),
    floatingLabelStyle: const TextStyle(color: _primary, fontSize: 13),
    prefixIcon: Icon(icon, color: _muted, size: 20),
    suffixIcon: suffix,
    filled: true,
    fillColor: _field,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    enabledBorder: border(_border),
    disabledBorder: border(_border),
    focusedBorder: border(_primary, 1.4),
    errorBorder: border(const Color(0xffff6b70)),
  );
}
