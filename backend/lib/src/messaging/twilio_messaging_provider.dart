import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/outside_limits.dart';
import 'messaging_models.dart';
import 'messaging_provider.dart';

/// Twilio Programmable Messaging adapter (WhatsApp + SMS). Form-POSTs to the
/// Messages API with Basic auth; WhatsApp uses the `whatsapp:` address prefix.
/// Credentials come from env (never the repo). Design:
/// docs/design/messaging-notifications.md §3.
///
/// NOTE: approved-template (`ContentSid`) sends are a follow-up — until templates
/// are approved, WhatsApp degrades to SMS at the service layer.
class TwilioMessagingProvider implements MessagingProvider {
  TwilioMessagingProvider({
    required this.accountSid,
    required this.authToken,
    required this.smsFrom,
    this.whatsAppFrom,
    this.statusCallback,
    http.Client? client,
    Duration limit = kSendLimit,
  }) : _client = LimitedClient(limit, inner: client);

  final String accountSid;
  final String authToken;
  final String smsFrom;

  /// WhatsApp sender (E.164, no `whatsapp:` prefix). Null until a WhatsApp
  /// sender is approved (SMS-first launch) — WhatsApp sends then fall back to SMS.
  final String? whatsAppFrom;

  /// Delivery-status callback URL passed to Twilio per message. When set, Twilio
  /// POSTs status updates to it (→ the status webhook → outbox). Null = no tracking.
  final String? statusCallback;
  final http.Client _client;

  Uri get _endpoint => Uri.parse(
    'https://api.twilio.com/2010-04-01/Accounts/$accountSid/Messages.json',
  );

  @override
  Future<ProviderSendResult> send({
    required String to,
    required MessageChannel channel,
    required String body,
  }) async {
    final isWhatsApp = channel == MessageChannel.whatsApp;
    if (isWhatsApp && whatsAppFrom == null) {
      // No WhatsApp sender configured yet — signal not-ok so the service falls
      // back to SMS, without a wasted API call.
      return (
        ok: false,
        providerMessageId: null,
        error: 'whatsapp_not_configured',
      );
    }
    final from = isWhatsApp ? 'whatsapp:$whatsAppFrom' : smsFrom;
    final dest = isWhatsApp ? 'whatsapp:$to' : to;
    final auth = base64Encode(utf8.encode('$accountSid:$authToken'));
    final form = {
      'To': dest,
      'From': from,
      'Body': body,
      if (statusCallback != null) 'StatusCallback': statusCallback!,
    };
    try {
      final res = await _client.post(
        _endpoint,
        headers: {
          'Authorization': 'Basic $auth',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: form,
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        return (
          ok: true,
          providerMessageId: json['sid'] as String?,
          error: null,
        );
      }
      return (
        ok: false,
        providerMessageId: null,
        error: 'twilio_${res.statusCode}',
      );
    } catch (_) {
      return (ok: false, providerMessageId: null, error: 'twilio_unreachable');
    }
  }
}
