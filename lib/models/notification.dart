/// One in-app notification. Title and body come in both languages.
class AppNotification {
  final int id;
  final String type;
  final String severity;
  final Map<String, dynamic> title;
  final Map<String, dynamic> body;
  /// The company it is about.
  final int organizationId;
  final String? companyName;
  final DateTime? createdAt;
  final bool read;

  AppNotification.fromJson(Map<String, dynamic> j)
      : id = (j['id'] as num).toInt(),
        type = '${j['type']}',
        severity = '${j['severity']}',
        title = (j['title'] as Map).cast<String, dynamic>(),
        body = (j['body'] as Map).cast<String, dynamic>(),
        organizationId = (j['organizationId'] as num?)?.toInt() ?? 0,
        companyName = j['companyName'] as String?,
        createdAt = DateTime.tryParse('${j['createdAt'] ?? ''}'),
        read = j['readAt'] != null;
}

class NotificationPage {
  final int unreadCount;
  final List<AppNotification> items;

  NotificationPage.fromJson(Map<String, dynamic> j)
      : unreadCount = (j['unreadCount'] as num?)?.toInt() ?? 0,
        items = [
          for (final i in (j['items'] as List? ?? const []))
            AppNotification.fromJson(i as Map<String, dynamic>),
        ];
}
