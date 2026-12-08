part of 'gt_trip_cards.dart';

// ── Chat with the driver / technician ────────────────────────────────────────

class BookingChatCard extends ConsumerStatefulWidget {
  const BookingChatCard({
    super.key,
    required this.bookingId,
    this.trackingToken,
    this.isLogistics = true,
  });

  final int bookingId;
  final String? trackingToken;

  /// Goods trip → "driver"; any other service → "technician".
  final bool isLogistics;

  @override
  ConsumerState<BookingChatCard> createState() => _BookingChatCardState();
}

class _BookingChatCardState extends ConsumerState<BookingChatCard> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = const [];
  Timer? _poll;
  bool _open = false;
  bool _sending = false;
  bool _unavailable = false;

  String get _path => '/booking/${widget.bookingId}/messages/';
  Map<String, dynamic>? get _query =>
      (widget.trackingToken ?? '').isEmpty ? null : {'token': widget.trackingToken};

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    _poll?.cancel();
    if (_open) {
      _fetch();
      _poll = Timer.periodic(const Duration(seconds: 10), (_) => _fetch());
    }
  }

  Future<void> _fetch() async {
    try {
      final res = await ref.read(apiClientProvider).get(_path, queryParameters: _query);
      final body = res.data;
      final raw = body is Map ? (body['data'] ?? body['results']) : body;
      final list = <Map<String, dynamic>>[
        for (final m in (raw is List ? raw : const []))
          if (m is Map) Map<String, dynamic>.from(m),
      ];
      if (!mounted) return;
      final grew = list.length != _messages.length;
      setState(() => _messages = list);
      if (grew) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    } on DioException catch (e) {
      final c = e.response?.statusCode;
      if ((c == 401 || c == 403) && mounted) setState(() => _unavailable = true);
    } catch (e) {
      AppLogger.d('[SWALLOWED]', 'gt_trip_cards:1751 $e'); // best-effort; logged in debug builds only
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(apiClientProvider).post(
            _path,
            data: {'body': text, if ((widget.trackingToken ?? '').isNotEmpty) 'token': widget.trackingToken},
            queryParameters: _query,
          );
      _input.clear();
      await _fetch();
    } on DioException catch (e) {
      final c = e.response?.statusCode;
      if (mounted) {
        if (c == 401 || c == 403) {
          setState(() => _unavailable = true);
        } else {
          AppToast.show(context, _errorText(e, 'Message could not be sent.'),
              type: AppToastType.error);
        }
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unavailable) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: _cardDeco(Colors.white, const Color(0xFFE6E8EE)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _toggle,
            child: Row(
              children: [
                const Icon(Icons.chat_bubble_outline_rounded, size: 18, color: AppColors.navy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.isLogistics ? 'Chat with your driver' : 'Chat with your technician',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.navy)),
                ),
                Icon(_open ? Icons.expand_less : Icons.expand_more, color: AppColors.textSecondary),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: _messages.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('No messages yet. Say hello!',
                          style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      shrinkWrap: true,
                      itemCount: _messages.length,
                      itemBuilder: (_, i) {
                        final m = _messages[i];
                        final mine = (m['sender_persona'] ?? '').toString().toLowerCase() == 'customer';
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            constraints: const BoxConstraints(maxWidth: 260),
                            decoration: BoxDecoration(
                              color: mine ? AppColors.navy : AppColors.surfaceVariant,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!mine && (m['sender_name'] ?? '').toString().isNotEmpty)
                                  Text(m['sender_name'].toString(),
                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                                Text((m['body'] ?? '').toString(),
                                    style: TextStyle(fontSize: 13, color: mine ? Colors.white : AppColors.textPrimary)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: _fieldDeco('Type a message'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
