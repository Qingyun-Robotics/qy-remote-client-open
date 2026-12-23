import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../robot.dart';
import 'control_workspace.dart';
import '../desktop_style.dart';
import 'key_hint.dart';

/// 由控制页承载滚动和急停。设备文件选择在设备列表中进行。
class AudioPanel extends StatefulWidget {
  const AudioPanel({
    super.key,
    required this.robot,
    required this.sn,
    required this.enabled,
    required this.onError,
    required this.onBusy,
  });
  final RobotSdk robot;
  final String sn;
  final bool enabled;
  final ValueChanged<RobotException> onError;
  final ValueChanged<bool> onBusy;

  @override
  State<AudioPanel> createState() => _AudioPanelState();
}

class _AudioPanelState extends State<AudioPanel> {
  final _text = TextEditingController();
  final _count = TextEditingController(text: '3');
  final _interval = TextEditingController(text: '2');
  bool _library = false, _loop = false, _manage = false;
  bool _busy = false, _stopping = false, _loading = false, _saving = false;
  String? _notice, _confirmDelete;
  int? _editing;
  String _draft = "";
  List<String>? _phrases;
  List<SpeechVoice> _voices = const [];
  SpeechVoice? _voice;
  AudioLibrary? _catalog;
  int _operation = 0;

  bool get _available => widget.enabled && !_busy && !_saving;
  bool get _canStop => widget.enabled && !_stopping;

  @override
  void initState() {
    super.initState();
    _loadPhrases();
    if (!widget.robot.usesLan(widget.sn)) _loadVoices();
  }

  @override
  void dispose() {
    _text.dispose();
    _count.dispose();
    _interval.dispose();
    super.dispose();
  }

  void _error(Object e) {
    if (!mounted) return;
    final error = e is RobotException
        ? e
        : const RobotException('操作未完成，请刷新后重试');
    setState(() => _notice = error.message);
    widget.onError(error);
  }

  Future<void> _loadPhrases() async {
    try {
      final values = await widget.robot.readPhrases();
      if (mounted) setState(() => _phrases = values);
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _loadVoices() async {
    try {
      final available = await widget.robot.speechVoices(widget.sn);
      if (mounted) setState(() => _voices = available);
    } on RobotException catch (e) {
      // 可选能力关闭时仍允许设备原声播报。
      if (e.expired) _error(e);
    } on TypeError {
      // 可选音色列表格式不匹配时不展示选择器。
    }
  }

  Future<void> _loadLibrary() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _confirmDelete = null;
    });
    try {
      final result = await widget.robot.audioLibrary(widget.sn);
      if (mounted) setState(() => _catalog = result);
    } catch (e) {
      if (mounted) _catalog = null;
      _error(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(
    Future<void> Function() send,
    String success, {
    bool stop = false,
    bool reload = false,
  }) async {
    if (stop ? !_canStop : !_available) return;
    FocusScope.of(context).unfocus();
    final current = ++_operation;
    setState(() {
      _busy = true;
      _stopping = stop;
      _notice = stop ? '正在停止…' : '等待设备确认…';
      _confirmDelete = null;
    });
    widget.onBusy(true);
    try {
      await send();
      if (!mounted || current != _operation) return;
      setState(() => _notice = widget.robot.demo ? '演示 · $success' : success);
      if (reload) await _loadLibrary();
    } catch (e) {
      if (current == _operation || (e is RobotException && e.expired))
        _error(e);
    } finally {
      if (mounted && current == _operation) {
        setState(() {
          _busy = false;
          _stopping = false;
        });
        widget.onBusy(false);
      }
    }
  }

  Future<void> _save(List<String> next, {bool clear = false}) async {
    if (!_available) return;
    setState(() {
      _saving = true;
      _confirmDelete = null;
    });
    try {
      await widget.robot.writePhrases(next);
      if (!mounted) return;
      setState(() {
        _phrases = next.map((v) => v.trim()).toList();
        _notice = '快捷语已保存';
        if (clear) {
          _text.text = _editing == null ? "" : _draft;
          _editing = null;
        }
      });
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _storePhrase() {
    final next = [..._phrases!];
    final editing = _editing;
    if (editing != null) {
      next[editing] = _text.text;
    } else {
      next.insert(0, _text.text);
    }
    _save(next, clear: true);
  }

  void _movePhrase(int index, int shift) {
    final next = [..._phrases!];
    final value = next.removeAt(index);
    next.insert(index + shift, value);
    _save(next);
  }

  int get _times {
    if (!_loop) return 1;
    final count = int.tryParse(_count.text);
    if (count == null || count < 2 || count > 1000) {
      throw const RobotException('循环次数须为 2 至 1000');
    }
    return count;
  }

  int get _delay => _loop ? int.tryParse(_interval.text) ?? -1 : 0;

  void _speak(String text, {bool draft = false}) {
    final voice = _loop ? null : _voice;
    _run(() async {
      final current = _operation;
      await widget.robot.speakText(
        widget.sn,
        text,
        count: _times,
        interval: _delay,
        voice: voice,
      );
      if (mounted && current == _operation && draft && _text.text == text)
        _text.clear();
    }, voice != null ? '云端已受理播报请求' : '设备已受理播报请求');
  }

  Widget _number(String label, TextEditingController controller) => SizedBox(
    width: 128,
    child: TextField(
      controller: controller,
      enabled: _available,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );

  Widget _modes() => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final loop in [false, true])
        ChoiceChip(
          selected: _loop == loop,
          onSelected: _available ? (_) => setState(() => _loop = loop) : null,
          label: Text(loop ? '有限循环' : '单次'),
        ).withEnterHint(widget.robot.isDesktop),
      if (_loop) ...[
        _number('次数 2–1000', _count),
        _number('间隔秒数 0–3600', _interval),
        Text(
          '循环由设备执行，离开页面后仍可能继续。请在退出前停止。',
          style: TextStyle(
            color: widget.robot.isDesktop
                ? const Color(0xffff9186)
                : ControlWorkspace.danger,
            fontSize: 12,
          ),
        ),
      ],
    ],
  );

  void _sendDraft() {
    if (!_available ||
        _library ||
        _editing != null ||
        _text.value.composing.isValid && !_text.value.composing.isCollapsed)
      return;
    _speak(_text.text, draft: true);
  }

  Widget _draftField() {
    final field = TextField(
      controller: _text,
      enabled: _available,
      autofocus: widget.robot.isDesktop,
      maxLength: 100,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        hintText: _editing == null ? '输入要播报的文字' : '修改快捷语',
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
    if (!widget.robot.isDesktop) return field;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          includeRepeats: false,
        ): _sendDraft,
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): _sendDraft,
      },
      child: field,
    );
  }

  Widget _speech() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _draftField(),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 6,
        children: [
          if (_editing != null)
            TextButton(
              onPressed: _available
                  ? () => setState(() {
                      _editing = null;
                      _text.text = _draft;
                    })
                  : null,
              child: const Text('取消修改'),
            ).withEnterHint(widget.robot.isDesktop),
          TextButton(
            onPressed: _available && _phrases != null ? _storePhrase : null,
            child: Text(_editing == null ? '存为快捷语' : '保存修改'),
          ).withEnterHint(widget.robot.isDesktop),
          if (_editing == null)
            FilledButton.icon(
              onPressed: _available
                  ? () => _speak(_text.text, draft: true)
                  : null,
              icon: const Icon(Icons.send_rounded, size: 16),
              label: widget.robot.isDesktop && !widget.robot.isPhoneConsole
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('发送'),
                        const SizedBox(width: 6),
                        KeyHint(
                          Theme.of(context).platform == TargetPlatform.macOS
                              ? 'Cmd Enter'
                              : 'Ctrl Enter',
                        ),
                      ],
                    )
                  : const Text('发送'),
            ),
        ],
      ),
      if (!_loop && _voices.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('播报音色'),
            for (final voice in <SpeechVoice?>[null, ..._voices])
              ChoiceChip(
                label: Text(voice?.name ?? '设备原声'),
                selected: voice == _voice,
                onSelected: _available
                    ? (_) => setState(() => _voice = voice)
                    : null,
              ).withEnterHint(widget.robot.isDesktop),
          ],
        ),
      if (_phrases != null) ...[
        Row(
          children: [
            const Expanded(
              child: Text(
                '快捷语',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: _available && _editing == null
                  ? () => setState(() {
                      _manage = !_manage;
                      _confirmDelete = null;
                    })
                  : null,
              child: Text(_manage ? '完成' : '管理快捷语'),
            ).withEnterHint(widget.robot.isDesktop),
          ],
        ),
        if (_phrases!.isEmpty) const Text('将常用内容存为快捷语，方便下次播报。'),
        if (_manage)
          for (final (index, text) in _phrases!.indexed) _phraseRow(index, text)
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final text in _phrases!)
                ActionChip(
                  label: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: _available ? () => _speak(text) : null,
                ).withEnterHint(widget.robot.isDesktop),
            ],
          ),
      ],
    ],
  );

  Widget _phraseRow(int i, String text) {
    final edit = _available && _editing == null;
    final id = 'phrase-$text';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        Wrap(
          children: [
            IconButton(
              tooltip: '上移',
              onPressed: edit && i > 0 ? () => _movePhrase(i, -1) : null,
              icon: const Icon(Icons.arrow_upward),
            ).withEnterHint(widget.robot.isDesktop),
            IconButton(
              tooltip: '下移',
              onPressed: edit && i + 1 < _phrases!.length
                  ? () => _movePhrase(i, 1)
                  : null,
              icon: const Icon(Icons.arrow_downward),
            ).withEnterHint(widget.robot.isDesktop),
            IconButton(
              tooltip: '编辑快捷语',
              onPressed: edit
                  ? () => setState(() {
                      _draft = _text.text;
                      _editing = i;
                      _text.text = text;
                      _confirmDelete = null;
                    })
                  : null,
              icon: const Icon(Icons.edit_outlined),
            ).withEnterHint(widget.robot.isDesktop),
            _delete(id, edit, () => _save([..._phrases!]..removeAt(i))),
          ],
        ),
        const Divider(),
      ],
    );
  }

  Widget _delete(String id, bool enabled, VoidCallback onDelete) {
    if (_confirmDelete != id) {
      return IconButton(
        tooltip: '删除',
        onPressed: enabled ? () => setState(() => _confirmDelete = id) : null,
        icon: const Icon(Icons.delete_outline),
      ).withEnterHint(widget.robot.isDesktop);
    }
    return Wrap(
      children: [
        TextButton(
          onPressed: () => setState(() => _confirmDelete = null),
          child: const Text('取消'),
        ).withEnterHint(widget.robot.isDesktop),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: widget.robot.isDesktop
                ? const Color(0xffff9186)
                : ControlWorkspace.danger,
          ),
          onPressed: enabled
              ? () {
                  setState(() => _confirmDelete = null);
                  onDelete();
                }
              : null,
          child: const Text('确认删除'),
        ).withEnterHint(widget.robot.isDesktop),
      ],
    );
  }

  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Widget _clip(AudioClip clip) {
    final play = _available && !_loading && !clip.expired;
    final state = clip.expired
        ? '已过期，请重新上传'
        : clip.saved
        ? '已保存到设备'
        : '等待保存';
    return Card.outlined(
      color: widget.robot.isDesktop ? consoleSurface : ControlWorkspace.surface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              clip.name,
              style: TextStyle(
                color: widget.robot.isDesktop
                    ? Colors.white
                    : ControlWorkspace.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              '$state  ·  ${_mb(clip.size)} MB',
              style: TextStyle(
                color: widget.robot.isDesktop
                    ? Colors.white70
                    : ControlWorkspace.textMuted,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (!clip.saved && !clip.expired)
                  TextButton(
                    onPressed: play
                        ? () => _run(
                            () => widget.robot.saveAudio(widget.sn, clip.id),
                            '设备已确认保存',
                            reload: true,
                          )
                        : null,
                    child: const Text('保存到设备'),
                  ).withEnterHint(widget.robot.isDesktop),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('播放'),
                  onPressed: play
                      ? () => _run(
                          () => widget.robot.playAudio(
                            widget.sn,
                            clip.id,
                            count: _times,
                            interval: _delay,
                          ),
                          '设备已受理播放请求',
                          reload: true,
                        )
                      : null,
                ).withEnterHint(widget.robot.isDesktop),
                _delete(
                  'clip-${clip.id}',
                  _available && !_loading,
                  () => _run(
                    () => widget.robot.deleteAudio(
                      widget.sn,
                      clip.id,
                      confirmed: true,
                    ),
                    '已删除音频',
                    reload: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _libraryView() {
    final catalog = _catalog;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('上传新音频请先退出控制，前往设备详情选择文件。'),
        Row(
          children: [
            Expanded(
              child: Text(
                catalog == null
                    ? '设备音频库'
                    : '${catalog.clips.length}/${catalog.capacity} 个 · ${_mb(catalog.used)}/${_mb(catalog.limit)} MB',
              ),
            ),
            IconButton(
              tooltip: '刷新音频库',
              icon: const Icon(Icons.refresh),
              onPressed: _available && !_loading ? _loadLibrary : null,
            ).withEnterHint(widget.robot.isDesktop),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (catalog != null && catalog.clips.isEmpty) const Text('还没有音频'),
        if (catalog != null)
          for (final clip in catalog.clips) _clip(clip),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final library in [
            false,
            if (!widget.robot.usesLan(widget.sn)) true,
          ])
            ChoiceChip(
              label: Text(library ? '设备音频库' : '文字播报'),
              selected: library == _library,
              onSelected: _available
                  ? (_) {
                      setState(() {
                        _library = library;
                        _notice = null;
                        _confirmDelete = null;
                      });
                      if (library) _loadLibrary();
                    }
                  : null,
            ).withEnterHint(widget.robot.isDesktop),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: widget.robot.isDesktop
                  ? const Color(0xffff9186)
                  : ControlWorkspace.danger,
            ),
            onPressed: _canStop
                ? () => _run(
                    () => _library
                        ? widget.robot.stopAudio(widget.sn)
                        : widget.robot.stopSpeech(widget.sn),
                    _library ? '设备已确认停止音频' : '已请求停止播报',
                    stop: true,
                  )
                : null,
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: Text(_library ? '停止播放' : '停止播报'),
          ).withEnterHint(widget.robot.isDesktop),
        ],
      ),
      if (_notice != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _notice!,
            style: TextStyle(
              color: widget.robot.isDesktop
                  ? consoleAccent
                  : ControlWorkspace.accent,
            ),
          ),
        ),
      const SizedBox(height: 8),
      _modes(),
      const SizedBox(height: 10),
      if (_library) _libraryView() else _speech(),
    ],
  );
}
