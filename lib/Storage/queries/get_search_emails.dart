import "package:iitk_mail_client/Storage/models/email.dart";
import "package:logger/logger.dart";
import "../initializeobjectbox.dart";
import "../../objectbox.g.dart";
import "../models/advanced_settings_model.dart";
import "../services/imap_service.dart";
import "../services/save_mails_to_objbox.dart";
import "package:enough_mail/enough_mail.dart";

final logger = Logger();

Future<List<Email>> getSearchEmails({
  required String searchText,
  required String from,
  required DateTime? dateFrom,
  required DateTime? dateTo,
  required bool unread,
  required bool flagged,
  required bool hasAttachment,
  required String username,
  required String password,
  required EmailSettingsModel emailSettings,
}) async {
  logger.i("search emails from date: $dateFrom");

  // Fetch emails from IMAP before filtering, so the local DB is up to date.
  if (dateFrom != null) {
    await _fetchEmailsFromDate(
      dateFrom: dateFrom,
      emailSettings: emailSettings,
      username: username,
      password: password,
    );
  }

  return getFilteredEmails(
    searchText: searchText,
    from: from,
    dateFrom: dateFrom,
    dateTo: dateTo,
    unread: unread,
    flagged: flagged,
    hasAttachment: hasAttachment,
  );
}

Future<void> _fetchEmailsFromDate({
  required DateTime dateFrom,
  required EmailSettingsModel emailSettings,
  required String username,
  required String password,
}) async {
  final String serverName = emailSettings.imapServer;
  final int? port = int.tryParse(emailSettings.imapPort);

  if (port == null) {
    logger.e("Invalid IMAP port: ${emailSettings.imapPort}");
    return;
  }

  final client = ImapClient(isLogEnabled: false);

  try {
    await client.connectToServer(serverName, port, isSecure: port == 993);
    await client.login(username, password);
    await client.selectInbox();

    final String imapDate = _formatImapDate(dateFrom);

    // Use IMAP SEARCH with SINCE key, then fetch matching messages.
    final searchResult = await client.searchMessages(
      criteria: 'SINCE $imapDate',
    );

    final sequenceSet = searchResult.messages.join(',');
    if (sequenceSet.isEmpty) {
      logger.i("No messages found since $imapDate");
      return;
    }

    final fetchResult = await client.fetchMessagesByCriteria(
      '$sequenceSet (UID FLAGS BODY.PEEK[])',
    );

    logger.i("Fetched ${fetchResult.messages.length} emails from IMAP from $imapDate");

    if (fetchResult.messages.isNotEmpty) {
      // Use updateDatabase (merge) instead of saveEmailsToDatabase (which clears).
      await updateDatabase(fetchResult.messages);
    }
  } on ImapException catch (e) {
    logger.e("IMAP failed during date search: $e");
  } finally {
    await client.logout();
  }
}

String _formatImapDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final day = date.day.toString().padLeft(2, '0');
  final month = months[date.month - 1];
  final year = date.year.toString();
  return '$day-$month-$year';
}
