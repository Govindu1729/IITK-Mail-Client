import 'dart:io';

import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/material.dart';
import '../models/advanced_settings_model.dart';
import 'package:iitk_mail_client/services/save_address_to_objbox.dart';

/// Sends an email via SMTP, then stores a copy in the IMAP "Sent" mailbox.
///
/// [to] is required; [cc] and [bcc] are optional.
class EmailSender {
  static Future<void> sendEmail({
    required String username,
    required String password,
    required List<String> to,
    List<String>? cc,
    List<String>? bcc,
    required String subject,
    required String body,
    required Function(String, Color) onResult,
    required EmailSettingsModel emailSettings,
    List<String>? attachmentPaths,
  }) async {
    final String smtpServerName = emailSettings.smtpServer;
    final int smtpPort = int.parse(emailSettings.smtpPort);
    final String imapServerName = emailSettings.imapServer;
    final int imapPort = int.parse(emailSettings.imapPort);
    final String domainName = emailSettings.domain;

    final client = SmtpClient('enough_mail', isLogEnabled: true);
    final imapClient = ImapClient(isLogEnabled: true);

    try {
      await client.connectToServer(smtpServerName, smtpPort,
          isSecure: smtpPort == 465);
      await client.ehlo();
      await client.authenticate(username, password, AuthMechanism.plain);

      final builder = MessageBuilder.prepareMultipartAlternativeMessage(
        plainText: body,
        htmlText: "<p>$body</p>",
      )
        ..from = [MailAddress(username, '$username@$domainName')]
        ..to = to.map((e) => MailAddress(e, e)).toList()
        ..subject = subject;

      if (cc != null && cc.isNotEmpty) {
        builder.cc = cc.map((e) => MailAddress(e, e)).toList();
      }

      if (bcc != null && bcc.isNotEmpty) {
        builder.bcc = bcc.map((e) => MailAddress(e, e)).toList();
      }

      if (attachmentPaths != null) {
        for (String filePath in attachmentPaths) {
          final file = File(filePath);
          await builder.addFile(
              file, MediaSubtype.applicationOctetStream.mediaType);
        }
      }

      final mimeMessage = builder.buildMimeMessage();
      final sendResponse = await client.sendMessage(mimeMessage);

      try {
        await imapClient.connectToServer(imapServerName, imapPort,
            isSecure: imapPort == 993);
        await imapClient.login(username, password);

        final mailboxPath = 'INBOX.Sent';
        final mailbox = await imapClient.selectMailboxByPath(mailboxPath);

        await imapClient.appendMessage(mimeMessage, targetMailbox: mailbox);
      } on ImapException catch (e) {
        onResult("Failed saving mail in sent mailbox: $e", Colors.red);
      } finally {
        await imapClient.logout();
      }

      if (sendResponse.isOkStatus) {
        saveAddressToDatabase(to);
        if (cc != null && cc.isNotEmpty) saveAddressToDatabase(cc);
        if (bcc != null && bcc.isNotEmpty) saveAddressToDatabase(bcc);
        onResult('Email sent successfully', Colors.green);
      } else {
        onResult(
            'Failed to send email: Failed to establish connection with server',
            Colors.red);
      }
    } on ImapException catch (e) {
      onResult("Failed saving mail in sent mailbox $e", Colors.red);
    } catch (e) {
      onResult('Failed to send email: $e', Colors.red);
    } finally {
      await client.quit();
    }
  }
}
