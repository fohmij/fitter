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
    'Wie viele Schritte fehlen mir noch?',
  ];

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_AiChatMessage> _messages = <_AiChatMessage>[];

  OnDeviceAiStatusInfo _status = const OnDeviceAiStatusInfo(
    availability: OnDeviceAiAvailability.checking,
  );
  int _downloadedBytes = 0;
  bool _generating = false;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  @override
  void dispose() {
    widget.aiClient.cancelGeneration();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    setState(() {
      _status = const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.checking,
      );
    });
    final info = await widget.aiClient.checkStatus();
    if (!mounted) return;
    setState(() => _status = info);
  }

  Future<void> _downloadModel() async {
    setState(() {
      _downloadedBytes = 0;
      _status = const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.downloading,
      );
    });
    final info = await widget.aiClient.downloadModel(
      onProgress: (bytes) {
        if (!mounted) return;
        setState(() => _downloadedBytes = bytes);
      },
    );
    if (!mounted) return;
    setState(() => _status = info);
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

  String _statusSubtitle() {
    return switch (_status.availability) {
      OnDeviceAiAvailability.checking => 'Prüfe Gemini Nano auf diesem Gerät…',
      OnDeviceAiAvailability.available => _status.modelName?.isNotEmpty == true
          ? '${_status.modelName} · Offline bereit'
          : 'Gemini Nano · Offline bereit',
      OnDeviceAiAvailability.downloadable => 'Gemini Nano verfügbar · Einmaliger Download nötig',
      OnDeviceAiAvailability.downloading => _downloadedBytes > 0
          ? 'Lade Modell… ${(_downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
          : 'Lade Gemini Nano über AICore…',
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
                  ? 'Gemini Nano wird heruntergeladen'
                  : isDownloadable
                      ? 'Modell einmalig laden'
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
                  ? 'Android AICore lädt das lokale Modell herunter. Danach läuft der KI-Assistent komplett offline.'
                  : isDownloadable
                      ? 'Nach dem einmaligen Download über Android AICore läuft der Assistent komplett offline auf deinem Gerät.'
                      : (_status.message?.isNotEmpty == true
                          ? _status.message!
                          : 'Google ML Kit GenAI (Gemini Nano) benötigt ein unterstütztes Android-Gerät mit aktuellem AICore und gesperrtem Bootloader.'),
              style: TextStyle(color: muted, fontSize: 12.5, height: 1.4),
            ),
            if (isDownloading) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(minHeight: 4),
            ] else ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (isDownloadable)
                    FilledButton.icon(
                      key: const Key('ai-download-button'),
                      onPressed: _downloadModel,
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Modell laden'),
                    )
                  else
                    OutlinedButton.icon(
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
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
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
              Text(
                message.text,
                style: TextStyle(
                  color: isUser
                      ? Colors.white
                      : (message.isError
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : ink),
                  fontSize: 14,
                  height: 1.4,
                ),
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
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Frag mich zu deinen Trainings, Schritten oder deinem Gewicht – oder schreib einfach, was du eintragen möchtest.',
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
            child: Row(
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
