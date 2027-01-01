import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';
import 'on_device_ai.dart';

Future<void> showAiAssistantSheet(
  BuildContext context, {
  required FitnessStore store,
  OnDeviceAiClient? aiClient,
  void Function(DateTime savedDay)? onActivitySaved,
  VoidCallback? onWeightSaved,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: AiAssistantSheet(
        store: store,
        aiClient: aiClient ?? OnDeviceAiClient(),
        onActivitySaved: onActivitySaved,
        onWeightSaved: onWeightSaved,
      ),
    ),
  );
}

class _AiChatMessage {
  final bool isUser;
  final String text;
  final AiProposedEntry? proposal;
  bool saved = false;
  bool dismissed = false;
  final bool isError;

  _AiChatMessage({
    required this.isUser,
    required this.text,
    this.proposal,
    this.isError = false,
  });
}

class AiAssistantSheet extends StatefulWidget {
  final FitnessStore store;
  final OnDeviceAiClient aiClient;
  final void Function(DateTime savedDay)? onActivitySaved;
  final VoidCallback? onWeightSaved;

  const AiAssistantSheet({
    super.key,
    required this.store,
    required this.aiClient,
    this.onActivitySaved,
    this.onWeightSaved,
  });

  @override
  State<AiAssistantSheet> createState() => _AiAssistantSheetState();
}

class _AiAssistantSheetState extends State<AiAssistantSheet> {
  static const List<String> _quickPrompts = <String>[
    '5 km Laufen in 28 Min eintragen',
    '78,5 kg Gewicht heute morgens',
    'Wie lief meine Woche bisher?',
    'Was sind meine persönlichen Rekorde?',
    'Wie war mein letzter Monat im Vergleich?',
  ];

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_AiChatMessage> _messages = <_AiChatMessage>[];

  OnDeviceAiStatusInfo _status = const OnDeviceAiStatusInfo(
    availability: OnDeviceAiAvailability.checking,
  );
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _downloadDetail;
  bool _warmingUp = false;
  bool _generating = false;
  Timer? _statusPollTimer;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  @override
  void dispose() {
    _statusPollTimer?.cancel();
    widget.aiClient.cancelGeneration();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _syncPolling() {
    if (_status.availability == OnDeviceAiAvailability.downloading) {
      _statusPollTimer ??= Timer.periodic(
        const Duration(seconds: 3),
        (_) => _checkStatus(silent: true),
      );
    } else {
      _statusPollTimer?.cancel();
      _statusPollTimer = null;
    }
  }

  Future<void> _checkStatus({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _status = const OnDeviceAiStatusInfo(
          availability: OnDeviceAiAvailability.checking,
        );
      });
    }
    final info = await widget.aiClient.checkStatus();
    if (!mounted) return;
    setState(() {
      _status = info;
      if (info.downloadedBytes > 0) _downloadedBytes = info.downloadedBytes;
      if (info.totalBytes > 0) _totalBytes = info.totalBytes;
      if (info.message?.isNotEmpty == true) _downloadDetail = info.message;
      if (info.availability == OnDeviceAiAvailability.available) {
        _downloadDetail = null;
      }
    });
    _syncPolling();
  }

  Future<void> _downloadModel({bool forceRestart = false}) async {
    setState(() {
      _downloadedBytes = 0;
      _totalBytes = 0;
      _downloadDetail = 'Starte Download über Android AICore…';
      _status = const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.downloading,
      );
    });
    _syncPolling();
    final info = await widget.aiClient.downloadModel(
      forceRestart: forceRestart,
      onProgress: (downloaded, total, detail) {
        if (!mounted) return;
        setState(() {
          _downloadedBytes = downloaded;
          if (total > 0) _totalBytes = total;
          if (detail != null && detail.isNotEmpty) _downloadDetail = detail;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _status = info;
      if (info.downloadedBytes > 0) _downloadedBytes = info.downloadedBytes;
      if (info.totalBytes > 0) _totalBytes = info.totalBytes;
      if (info.message?.isNotEmpty == true) _downloadDetail = info.message;
      if (info.availability == OnDeviceAiAvailability.available) {
        _downloadDetail = null;
      }
    });
    _syncPolling();
  }

  Future<void> _tryWarmup() async {
    if (_warmingUp) return;
    setState(() {
      _warmingUp = true;
      _downloadDetail = 'Prüfe direkten Start von Gemini Nano…';
    });
    final info = await widget.aiClient.warmup();
    if (!mounted) return;
    setState(() {
      _warmingUp = false;
      _status = info;
      if (info.message?.isNotEmpty == true) {
        _downloadDetail = info.message;
      } else if (info.availability == OnDeviceAiAvailability.available) {
        _downloadDetail = null;
      }
    });
    _syncPolling();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || _generating) return;
    if (_status.availability != OnDeviceAiAvailability.available) return;

    final history = _messages
        .where((message) => !message.isError)
        .map((message) => AiChatTurn(isUser: message.isUser, text: message.text))
        .toList();

    _inputController.clear();
    setState(() {
      _messages.add(_AiChatMessage(isUser: true, text: text));
      _generating = true;
    });
    _scrollToBottom();

    try {
      final prompt = buildFitnessAiPrompt(
        store: widget.store,
        history: history,
        userMessage: text,
      );
      final rawReply = await widget.aiClient.generate(prompt);
      if (!mounted) return;
      final parsed = parseAiAssistantReply(
        rawReply,
        availableSports: widget.store.availableSports,
      );
      setState(() {
        _messages.add(_AiChatMessage(
          isUser: false,
          text: parsed.text,
          proposal: parsed.proposal,
        ));
        _generating = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages.add(_AiChatMessage(
          isUser: false,
          text: error.toString().replaceFirst('Bad state: ', ''),
          isError: true,
        ));
        _generating = false;
      });
    }
    _scrollToBottom();
  }

  void _saveProposal(_AiChatMessage message) {
    final proposal = message.proposal;
    if (proposal == null || message.saved) return;
    switch (proposal) {
      case AiProposedActivity():
        final entry = proposal.toSportEntry();
        widget.store.saveActivity(entry);
        setState(() => message.saved = true);
        widget.onActivitySaved?.call(entry.date);
      case AiProposedWeight():
        final entry = proposal.toWeightEntry();
        widget.store.saveWeight(entry);
        setState(() => message.saved = true);
        widget.onWeightSaved?.call();
    }
  }

  String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';

  String _statusSubtitle() {
    return switch (_status.availability) {
      OnDeviceAiAvailability.checking => 'Prüfe Gemini Nano auf diesem Gerät…',
      OnDeviceAiAvailability.available => _status.modelName?.isNotEmpty == true
          ? '${_status.modelName} · Offline bereit'
          : 'Gemini Nano · Offline bereit',
      OnDeviceAiAvailability.downloadable => 'Gemini Nano verfügbar · Einmaliger Download nötig',
      OnDeviceAiAvailability.downloading => _totalBytes > 0
          ? 'Lade Modell… ${_formatMb(_downloadedBytes)} / ${_formatMb(_totalBytes)}'
          : (_downloadedBytes > 0
              ? 'Lade Modell… ${_formatMb(_downloadedBytes)}'
              : 'AICore meldet: Download/Vorbereitung läuft…'),
      OnDeviceAiAvailability.unavailable => 'Auf diesem Gerät nicht verfügbar',
    };
  }

  Widget _buildStatusBanner() {
    if (_status.availability == OnDeviceAiAvailability.available) {
      return const SizedBox.shrink();
    }
    if (_status.availability == OnDeviceAiAvailability.checking) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Prüfe lokale Gemini-Nano-Unterstützung über Android AICore…',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isDownloading =
        _status.availability == OnDeviceAiAvailability.downloading;
    final isDownloadable =
        _status.availability == OnDeviceAiAvailability.downloadable;
    final double? progressValue = _totalBytes > 0
        ? (_downloadedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final detailText = _downloadDetail ?? _status.message;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isDownloading
                  ? 'AICore bereitet Gemini Nano vor'
                  : isDownloadable
                      ? 'Prompt-Modell einmalig laden'
                      : 'Gemini Nano nicht verfügbar',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isDownloading
                  ? 'Auch wenn AICore das Basismodell (~3 GB) schon gespeichert hat, lädt bzw. aktiviert Android beim ersten Start noch den Prompt-API-Adapter (oft nur im WLAN oder nach einem AICore-Update im Play Store).'
                  : isDownloadable
                      ? 'Nach dem einmaligen Download über Android AICore läuft der Assistent komplett offline auf deinem Gerät.'
                      : (_status.message?.isNotEmpty == true
                          ? _status.message!
                          : 'Google ML Kit GenAI (Gemini Nano) benötigt ein unterstütztes Android-Gerät mit aktuellem AICore und gesperrtem Bootloader.'),
              style: TextStyle(color: muted, fontSize: 12.5, height: 1.4),
            ),
            if (detailText != null && detailText.isNotEmpty && isDownloading) ...[
              const SizedBox(height: 8),
              Text(
                detailText,
                style: TextStyle(
                  color: ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (isDownloading) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: progressValue, minHeight: 4),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    key: const Key('ai-recheck-button'),
                    onPressed: _warmingUp ? null : _checkStatus,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Status prüfen'),
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('ai-warmup-button'),
                    onPressed: _warmingUp ? null : _tryWarmup,
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: Text(_warmingUp ? 'Starte…' : 'Trotzdem starten'),
                  ),
                  TextButton(
                    key: const Key('ai-restart-download-button'),
                    onPressed: _warmingUp
                        ? null
                        : () => _downloadModel(forceRestart: true),
                    child: const Text('Neu anstoßen'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (isDownloadable)
                    FilledButton.icon(
                      key: const Key('ai-download-button'),
                      onPressed: () => _downloadModel(),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Modell laden'),
                    ),
                  OutlinedButton.icon(
                    key: const Key('ai-recheck-button'),
                    onPressed: _checkStatus,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Erneut prüfen'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProposalCard(_AiChatMessage message) {
    final proposal = message.proposal;
    if (proposal == null || message.dismissed) return const SizedBox.shrink();
    final isActivity = proposal is AiProposedActivity;
    final icon = isActivity
        ? sportIcon(proposal.sport)
        : Icons.monitor_weight_outlined;
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: message.saved ? primary.withValues(alpha: .5) : border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: softBlue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: ink, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      proposal.headline,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      proposal.subtitle,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (message.saved)
            Row(
              children: [
                Icon(Icons.check_circle_rounded, color: primary, size: 17),
                const SizedBox(width: 6),
                Text(
                  'Gespeichert',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('ai-save-proposal-button'),
                  onPressed: () => _saveProposal(message),
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('Eintragen'),
                ),
                TextButton(
                  onPressed: () => setState(() => message.dismissed = true),
                  child: const Text('Verwerfen'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(_AiChatMessage message) {
    final isUser = message.isUser;
    final bubbleMaxWidth = math.min(
      MediaQuery.sizeOf(context).width * 0.84,
      380.0,
    );
    final textColor = isUser
        ? Colors.white
        : (message.isError
            ? Theme.of(context).colorScheme.onErrorContainer
            : ink);
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: isUser
                ? accent
                : (message.isError
                    ? Theme.of(context).colorScheme.errorContainer
                    : surface),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isUser ? 16 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 16),
            ),
            border: isUser ? null : Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isUser || message.isError)
                Text(
                  message.text,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    height: 1.4,
                  ),
                )
              else
                _AiFormattedMarkdown(
                  text: message.text,
                  textColor: textColor,
                ),
              if (!isUser && message.proposal != null)
                _buildProposalCard(message),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyChat(bool ready) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeGreen = isDark ? const Color(0xFF6DD5A1) : const Color(0xFF1E8E5A);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            key: const Key('ai-privacy-card'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: safeGreen.withValues(alpha: isDark ? 0.14 : 0.09),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: safeGreen.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_user_outlined, color: safeGreen, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Deine Daten bleiben sicher auf diesem Gerät',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Alle Trainings-, Schritt-, Gewichts-, Rekord- und Workout-Daten werden ausschließlich lokal über Gemini Nano verarbeitet und niemals an einen Server gesendet.',
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Frag mich zu allen deinen lokalen Trainings, Rekorden, Vorlagen, Challenges, Schritten oder deinem Gewichtsverlauf – oder schreib einfach, was du eintragen möchtest.',
            style: TextStyle(color: muted, fontSize: 13.5, height: 1.45),
          ),
          const SizedBox(height: 14),
          Text(
            'Beispiele',
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final prompt in _quickPrompts)
                ActionChip(
                  label: Text(prompt),
                  onPressed: ready && !_generating
                      ? () => _sendMessage(prompt)
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _status.availability == OnDeviceAiAvailability.available;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeGreen = isDark ? const Color(0xFF6DD5A1) : const Color(0xFF1E8E5A);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: softBlue,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Offline KI-Assistent',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ink,
                            ),
                          ),
                          Text(
                            _statusSubtitle(),
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (_messages.isNotEmpty)
                      IconButton(
                        tooltip: 'Chat leeren',
                        icon: Icon(Icons.delete_outline_rounded, color: muted),
                        onPressed: _generating
                            ? null
                            : () => setState(_messages.clear),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  key: const Key('ai-offline-privacy-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: safeGreen.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: safeGreen.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: safeGreen,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '100 % offline · Daten verlassen dein Gerät nicht',
                          style: TextStyle(
                            color: safeGreen,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _buildStatusBanner(),
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyChat(ready)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    itemCount: _messages.length + (_generating ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Denkt lokal nach…',
                                  style: TextStyle(color: muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return _buildMessageBubble(_messages[index]);
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: BoxDecoration(
              color: cardColor,
              border: Border(top: BorderSide(color: border)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('ai-prompt-field'),
                    controller: _inputController,
                    enabled: ready && !_generating,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: ready
                          ? 'Frag etwas oder trag Sport/Gewicht ein…'
                          : 'Warte auf Gemini Nano…',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const Key('ai-send-button'),
                  tooltip: 'Senden',
                  onPressed: ready && !_generating ? _sendMessage : null,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Leichtgewichtiger Markdown-Renderer für KI-Antworten (Überschriften,
/// Aufzählungen, nummerierte Listen, Fett/Kursiv, Inline-Code, Zitate, Codeblöcke).
class _AiFormattedMarkdown extends StatelessWidget {
  final String text;
  final Color textColor;

  const _AiFormattedMarkdown({
    required this.text,
    required this.textColor,
  });

  static final RegExp _headingRegex = RegExp(r'^(#{1,4})\s+(.+)$');
  static final RegExp _bulletRegex = RegExp(r'^(\s*)[-*•]\s+(.+)$');
  static final RegExp _orderedRegex = RegExp(r'^(\s*)(\d+)[.)]\s+(.+)$');
  static final RegExp _quoteRegex = RegExp(r'^>\s?(.*)$');
  static final RegExp _ruleRegex = RegExp(r'^(?:[-*_]\s*){3,}$');
  static final RegExp _inlineRegex = RegExp(
    r'(`[^`\n]+`|\*\*[^*\n]+?\*\*|__[^_\n]+?__|\*[^*\n]+?\*|(?<!\w)_[^_\n]+?_(?!\w))',
  );

  List<InlineSpan> _parseInline(
    String input,
    TextStyle baseStyle,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inlineRegex.allMatches(input)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: input.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`') && token.length >= 2) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (baseStyle.fontSize ?? 14) - 1,
            fontWeight: FontWeight.w600,
            backgroundColor: softBlue,
          ),
        ));
      } else if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: baseStyle.copyWith(fontWeight: FontWeight.w800),
        ));
      } else if ((token.startsWith('*') && token.endsWith('*')) ||
          (token.startsWith('_') && token.endsWith('_'))) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else {
        spans.add(TextSpan(text: token));
      }
      cursor = match.end;
    }
    if (cursor < input.length) {
      spans.add(TextSpan(text: input.substring(cursor)));
    }
    return spans;
  }

  Widget _richLine(String line, TextStyle style) => Text.rich(
        TextSpan(style: style, children: _parseInline(line, style)),
      );

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final baseStyle = TextStyle(
      color: textColor,
      fontSize: 14,
      height: 1.45,
    );
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final blocks = <Widget>[];
    var i = 0;

    void addBlock(Widget widget, {double topSpacing = 6}) {
      if (blocks.isNotEmpty) {
        blocks.add(SizedBox(height: topSpacing));
      }
      blocks.add(widget);
    }

    while (i < lines.length) {
      final rawLine = lines[i];
      final trimmed = rawLine.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      if (trimmed.startsWith('```')) {
        i++;
        final codeLines = <String>[];
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        addBlock(
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Text(
              codeLines.join('\n').trimRight(),
              style: TextStyle(
                color: textColor,
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
          topSpacing: 8,
        );
        continue;
      }

      if (_ruleRegex.hasMatch(trimmed)) {
        addBlock(Divider(height: 12, thickness: 1, color: border), topSpacing: 4);
        i++;
        continue;
      }

      final headingMatch = _headingRegex.firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final headingText = headingMatch.group(2)!.trim();
        final headingStyle = baseStyle.copyWith(
          fontSize: level <= 2 ? 15.5 : 14.5,
          fontWeight: FontWeight.w800,
          height: 1.3,
        );
        addBlock(_richLine(headingText, headingStyle), topSpacing: 9);
        i++;
        continue;
      }

      final bulletMatch = _bulletRegex.firstMatch(rawLine);
      if (bulletMatch != null) {
        final listItems = <Widget>[];
        while (i < lines.length) {
          final match = _bulletRegex.firstMatch(lines[i]);
          if (match == null) break;
          final indentSpaces = match.group(1)!.length;
          final indentLevel = (indentSpaces ~/ 2).clamp(0, 3);
          final content = match.group(2)!.trim();
          listItems.add(
            Padding(
              padding: EdgeInsets.only(
                left: indentLevel * 12.0,
                bottom: 4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 8),
                    child: Text(
                      indentLevel == 0 ? '•' : '◦',
                      style: TextStyle(
                        color: indentLevel == 0 ? primary : muted,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ),
                  Expanded(child: _richLine(content, baseStyle)),
                ],
              ),
            ),
          );
          i++;
        }
        addBlock(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: listItems,
          ),
          topSpacing: 6,
        );
        continue;
      }

      final orderedMatch = _orderedRegex.firstMatch(rawLine);
      if (orderedMatch != null) {
        final listItems = <Widget>[];
        while (i < lines.length) {
          final match = _orderedRegex.firstMatch(lines[i]);
          if (match == null) break;
          final indentSpaces = match.group(1)!.length;
          final indentLevel = (indentSpaces ~/ 2).clamp(0, 3);
          final number = match.group(2)!;
          final content = match.group(3)!.trim();
          listItems.add(
            Padding(
              padding: EdgeInsets.only(
                left: indentLevel * 12.0,
                bottom: 4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '$number.',
                      style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                  Expanded(child: _richLine(content, baseStyle)),
                ],
              ),
            ),
          );
          i++;
        }
        addBlock(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: listItems,
          ),
          topSpacing: 6,
        );
        continue;
      }

      final quoteMatch = _quoteRegex.firstMatch(trimmed);
      if (quoteMatch != null) {
        final quoteLines = <String>[];
        while (i < lines.length) {
          final match = _quoteRegex.firstMatch(lines[i].trim());
          if (match == null) break;
          quoteLines.add(match.group(1)!.trim());
          i++;
        }
        addBlock(
          Container(
            padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: primary.withValues(alpha: .6), width: 3),
              ),
            ),
            child: _richLine(
              quoteLines.join('\n'),
              baseStyle.copyWith(color: muted, fontStyle: FontStyle.italic),
            ),
          ),
          topSpacing: 6,
        );
        continue;
      }

      // Regulärer Absatz: aufeinanderfolgende Textzeilen zusammenfassen.
      final paragraphLines = <String>[];
      while (i < lines.length) {
        final current = lines[i];
        final currentTrimmed = current.trim();
        if (currentTrimmed.isEmpty ||
            currentTrimmed.startsWith('```') ||
            _ruleRegex.hasMatch(currentTrimmed) ||
            _headingRegex.hasMatch(currentTrimmed) ||
            _bulletRegex.hasMatch(current) ||
            _orderedRegex.hasMatch(current) ||
            _quoteRegex.hasMatch(currentTrimmed)) {
          break;
        }
        paragraphLines.add(currentTrimmed);
        i++;
      }
      addBlock(_richLine(paragraphLines.join('\n'), baseStyle), topSpacing: 7);
    }

    if (blocks.isEmpty) {
      return Text(text, style: baseStyle);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }
}

