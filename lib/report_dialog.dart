import 'package:flutter/material.dart';

import 'core/reporting.dart';

Future<void> showResponseReport(BuildContext context, String response) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          ReportDialog(response: response, reporting: Reporting.configured),
    );

class ReportDialog extends StatefulWidget {
  const ReportDialog({
    super.key,
    required this.response,
    required this.reporting,
  });

  final String response;
  final Reporting reporting;

  @override
  State<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<ReportDialog> {
  late final TextEditingController _excerpt = TextEditingController(
    text: String.fromCharCodes(
      widget.response.runes.take(Reporting.excerptLimit),
    ),
  );
  ReportReason? _reason;
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _excerpt.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || _sent || _reason == null) return;
    final text = _excerpt.text;
    if (text.trim().isEmpty ||
        text.trim().runes.length > Reporting.excerptLimit) {
      setState(() => _error = 'Enter an excerpt of up to 4,000 characters.');
      return;
    }
    setState(() {
      _error = null;
      _sending = true;
    });
    try {
      await widget.reporting.send(_reason!, text);
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Delivery could not be confirmed. Your edits are here if you want to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final destination = widget.reporting.endpoint;
    final unavailable = destination == null;
    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        title: Text(_sent ? 'Report sent' : 'Report response'),
        scrollable: true,
        content: _sent || unavailable
            ? Text(
                _sent
                    ? 'The reporting service accepted your report.'
                    : 'This build has no reporting service configured.',
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Send to ${destination.origin}'),
                  const SizedBox(height: 8),
                  const Text(
                    'Review the excerpt and remove any personal information. Only the reason and the text below are sent.',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<ReportReason>(
                    decoration: const InputDecoration(labelText: 'Reason'),
                    isExpanded: true,
                    initialValue: _reason,
                    items: [
                      for (final reason in ReportReason.values)
                        DropdownMenuItem(
                          value: reason,
                          child: Text(reason.label),
                        ),
                    ],
                    onChanged: _sending
                        ? null
                        : (value) => setState(() => _reason = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _excerpt,
                    readOnly: _sending,
                    decoration: const InputDecoration(
                      labelText: 'Response excerpt',
                    ),
                    maxLength: Reporting.excerptLimit,
                    minLines: 2,
                    maxLines: 5,
                  ),
                  if (_error case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: Text(_sent || unavailable ? 'Close' : 'Cancel'),
          ),
          if (!_sent && !unavailable)
            FilledButton(
              onPressed: _sending || _reason == null ? null : _send,
              child: Text(_sending ? 'Sending…' : 'Send report'),
            ),
        ],
      ),
    );
  }
}
