import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/data.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_widgets.dart';

/// Emergency contacts manager (Phase 10).
///
/// Reads/writes only through [ContactsRepository]. All validation messages come
/// from the repository so the UI never invents a different rule.
class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({
    super.key,
    required this.localData,
    required this.isDark,
    required this.isArabic,
  });

  final LocalData localData;
  final bool isDark;
  final bool isArabic;

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen> {
  ContactsRepository get _contacts => widget.localData.contacts;

  AppPalette get _p => AppPalette.byMode(widget.isDark);
  Color get _green => _p.safe;
  Color get _red => _p.danger;
  Color get _bg => _p.bg;
  Color get _card => _p.surface;
  Color get _text => _p.text;
  Color get _muted => _p.textMuted;

  String _tr(String ar, String en) => widget.isArabic ? ar : en;

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: _red, size: 21),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  Future<void> _showContactDialog({EmergencyContact? existing}) {
    return showDialog<void>(
      context: context,
      builder: (_) => _ContactDialog(
        contacts: _contacts,
        existing: existing,
        isDark: widget.isDark,
        isArabic: widget.isArabic,
      ),
    );
  }

  Future<void> _delete(EmergencyContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_tr('حذف جهة الاتصال', 'Delete contact')),
        content: Text(
          _tr(
            'هل تريد حذف ${contact.name}؟',
            'Delete ${contact.name}?',
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: _muted),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: _red,
              foregroundColor: _p.onDanger,
            ),
            child: Text(_tr('حذف', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _contacts.remove(contact.id);
    }
  }

  Future<void> _toggleActive(EmergencyContact contact) async {
    final result = await _contacts.update(
      contact.copyWith(isActive: !contact.isActive),
    );
    if (result.isFailure) _showError(result.error!.message);
  }

  Future<void> _move(List<EmergencyContact> contacts, int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= contacts.length) return;
    final ids = contacts.map((contact) => contact.id).toList();
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await _contacts.reorder(ids);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          foregroundColor: _text,
          elevation: 0,
          title: Text(
            _tr('جهات اتصال الطوارئ', 'Emergency contacts'),
            style: TextStyle(
              color: _text,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('add_contact_button'),
          onPressed: () => unawaited(_showContactDialog()),
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: Text(_tr('إضافة جهة اتصال', 'Add contact')),
        ),
        body: StreamBuilder<List<EmergencyContact>>(
          stream: _contacts.watchAll(),
          builder: (context, snapshot) {
            final contacts = snapshot.data ?? _contacts.all();
            final active = contacts.where((c) => c.isActive).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: StatusPill(
                    label: _tr(
                      '$active من ${ContactsRepository.maxActiveContacts} نشطة',
                      '$active of ${ContactsRepository.maxActiveContacts} active',
                    ),
                    color: active == 0 ? _p.warn : _green,
                    icon: Icons.people_alt_outlined,
                  ),
                ),
                Expanded(
                  child: contacts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconBadge(
                                  icon: Icons.group_add_outlined,
                                  color: _green,
                                  size: 72,
                                  radius: 24,
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  _tr(
                                    'لا توجد جهات اتصال بعد. أضف جهة واحدة على الأقل '
                                    'لاختبار التنبيهات.',
                                    'No contacts yet. Add at least one to test alerts.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _muted,
                                    fontSize: 14,
                                    height: 1.6,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          itemCount: contacts.length,
                          itemBuilder: (context, index) {
                            final contact = contacts[index];
                            return _contactCard(contacts, contact, index);
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _contactCard(
    List<EmergencyContact> contacts,
    EmergencyContact contact,
    int index,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      radius: AppRadius.card - 4,
      borderColor: contact.isActive
          ? _green.withValues(alpha: 0.35)
          : _p.border,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (contact.isActive ? _green : _muted)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '${contact.priority}',
              style: TextStyle(
                color: contact.isActive ? _green : _muted,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.name,
                  style: TextStyle(
                    color: _text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  contact.phoneDisplay.isEmpty
                      ? contact.phoneE164
                      : contact.phoneDisplay,
                  style: TextStyle(color: _muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Switch(
            value: contact.isActive,
            onChanged: (_) => _toggleActive(contact),
          ),
          PopupMenuButton<String>(
            color: _card,
            iconColor: _muted,
            onSelected: (value) {
              switch (value) {
                case 'edit':
                  unawaited(_showContactDialog(existing: contact));
                  break;
                case 'delete':
                  unawaited(_delete(contact));
                  break;
                case 'up':
                  unawaited(_move(contacts, index, -1));
                  break;
                case 'down':
                  unawaited(_move(contacts, index, 1));
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'edit',
                child: Text(_tr('تعديل', 'Edit')),
              ),
              PopupMenuItem(
                value: 'up',
                enabled: index > 0,
                child: Text(_tr('تحريك لأعلى', 'Move up')),
              ),
              PopupMenuItem(
                value: 'down',
                enabled: index < contacts.length - 1,
                child: Text(_tr('تحريك لأسفل', 'Move down')),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  _tr('حذف', 'Delete'),
                  style: TextStyle(color: _red),
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

/// Owns the dialog's text controllers so they are disposed only when the
/// dialog route itself is removed (not while it is still animating out).
class _ContactDialog extends StatefulWidget {
  const _ContactDialog({
    required this.contacts,
    required this.isDark,
    required this.isArabic,
    this.existing,
  });

  final ContactsRepository contacts;
  final bool isDark;
  final bool isArabic;
  final EmergencyContact? existing;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  String? _error;
  bool _saving = false;

  AppPalette get _p => AppPalette.byMode(widget.isDark);
  Color get _red => _p.danger;
  Color get _text => _p.text;
  Color get _muted => _p.textMuted;

  String _tr(String ar, String en) => widget.isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _phone = TextEditingController(
      text: existing != null && existing.phoneDisplay.isNotEmpty
          ? existing.phoneDisplay
          : existing?.phoneE164 ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final existing = widget.existing;
    final result = existing == null
        ? await widget.contacts.add(_name.text, _phone.text)
        : await widget.contacts.update(
            existing.copyWith(
              name: _name.text,
              phoneE164: _phone.text,
              phoneDisplay: _phone.text,
            ),
          );

    if (!mounted) return;
    if (result.isFailure) {
      setState(() {
        _saving = false;
        _error = result.error!.message;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? _tr('إضافة جهة اتصال', 'Add contact')
            : _tr('تعديل جهة الاتصال', 'Edit contact'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('contact_name_field'),
              controller: _name,
              autofocus: true,
              style: TextStyle(color: _text),
              decoration: InputDecoration(
                labelText: _tr('الاسم', 'Name'),
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('contact_phone_field'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              style: TextStyle(color: _text),
              decoration: InputDecoration(
                labelText: _tr('رقم الهاتف', 'Phone'),
                hintText: '01200000000',
                prefixIcon: const Icon(Icons.phone_outlined),
              ),
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(
                  color: _red,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: _muted),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(_tr('إلغاء', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('contact_save_button'),
          onPressed: _saving ? null : _save,
          child: Text(_tr('حفظ', 'Save')),
        ),
      ],
    );
  }
}
