import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/report.dart';
import '../services/report_store.dart';
import '../services/storage_persistence.dart';
import '../widgets/branded_title.dart';
import 'report_editor_screen.dart';

/// Lists all saved inspection reports, most recently updated first.
class ReportListScreen extends StatefulWidget {
  const ReportListScreen({super.key, required this.store});

  final ReportStore store;

  @override
  State<ReportListScreen> createState() => _ReportListScreenState();
}

class _ReportListScreenState extends State<ReportListScreen> {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');

  List<Report>? _reports;
  bool _loading = true;

  InspectorProfile _profile = const InspectorProfile();

  int _unreadable = 0;
  bool _unreadableDismissed = false;
  bool _storageWarning = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialise());
  }

  Future<void> _initialise() async {
    // Best effort: remove image bytes left behind by a crash. Never let this
    // block (or break) the first load of the reports.
    try {
      await widget.store.collectGarbage();
    } catch (_) {
      // Ignore: orphans are harmless and will be retried next start-up.
    }
    await _checkPersistentStorage();
    await _loadProfile();
    await _reload();
  }

  Future<void> _checkPersistentStorage() async {
    var persistent = false;
    try {
      persistent = await ensurePersistentStorage();
    } catch (_) {
      persistent = false;
    }
    if (!mounted) return;
    if (!persistent) setState(() => _storageWarning = true);
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await widget.store.loadProfile();
      if (!mounted) return;
      setState(() => _profile = profile);
    } catch (_) {
      // Keep the default (empty) profile if the settings can't be read.
    }
  }

  Future<void> _reload() async {
    try {
      final result = await widget.store.loadAll();
      if (!mounted) return;
      setState(() {
        _reports = result.reports;
        _unreadable = result.unreadable;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not load reports: $error')));
    }
  }

  Future<void> _openEditor(Report report) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) =>
            ReportEditorScreen(report: report, store: widget.store),
      ),
    );
    // The editor autosaves, so pick up the latest title/date and ordering.
    await _reload();
  }

  Future<InspectorProfile?> _showProfileDialog({
    required String title,
    String? description,
  }) {
    return showDialog<InspectorProfile>(
      context: context,
      builder: (dialogContext) => _ProfileDialog(
        title: title,
        description: description,
        initial: _profile,
      ),
    );
  }

  Future<bool> _saveProfile(InspectorProfile profile) async {
    try {
      await widget.store.saveProfile(profile);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save inspector profile: $error')),
        );
      }
      return false;
    }
    if (!mounted) return false;
    setState(() => _profile = profile);
    return true;
  }

  Future<void> _editProfile() async {
    final profile = await _showProfileDialog(title: 'Inspector profile');
    if (profile == null || !mounted) return;
    await _saveProfile(profile);
  }

  Future<void> _newReport() async {
    var profile = _profile;
    if (!profile.isSet) {
      final entered = await _showProfileDialog(
        title: 'Who is inspecting?',
        description:
            'Pre-fills “Prepared by” on new reports. You can change it later '
            'with the badge icon.',
      );
      if (!mounted || entered == null) return;
      if (!entered.isSet) return;
      await _saveProfile(entered);
      if (!mounted) return;
      profile = entered;
    }
    final report = Report.newDraft(
      inspector: profile.name,
      group: profile.group,
    );
    await widget.store.save(report);
    if (!mounted) return;
    await _openEditor(report);
  }

  Future<bool> _confirmDelete(Report report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete report?'),
        content: Text(
          '“${report.title}” and all of its photos will be deleted '
          'permanently from this device. Export it first if you need a copy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _deleteReport(Report report) async {
    // Remove the tile immediately so the Dismissible animation settles.
    setState(() {
      _reports = _reports?.where((r) => r.id != report.id).toList();
    });
    try {
      await widget.store.delete(report);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete report: $error')),
      );
      await _reload();
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Report deleted')));
  }

  String _subtitleFor(Report report) {
    final date = _dateFormat.format(report.date);
    final firstLine = report.participants
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    return firstLine.isEmpty ? date : '$date · $firstLine';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const BrandedTitle('Inspection Reports'),
        actions: [
          IconButton(
            onPressed: _editProfile,
            icon: const Icon(Icons.badge_outlined),
            tooltip: 'Inspector profile',
          ),
        ],
      ),
      body: Column(
        children: [
          if (_unreadable > 0 && !_unreadableDismissed)
            MaterialBanner(
              leading: const Icon(Icons.error_outline),
              content: Text(
                '$_unreadable saved report(s) could not be read. '
                'They have not been deleted.',
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _unreadableDismissed = true),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          if (_storageWarning)
            MaterialBanner(
              leading: const Icon(Icons.warning_amber_rounded),
              content: const Text(
                'This browser may delete saved reports when space is low. '
                'Open the app from its Home Screen icon to keep them safe.',
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _storageWarning = false),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(child: _buildBody()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newReport,
        icon: const Icon(Icons.add),
        label: const Text('New report'),
      ),
    );
  }

  Widget _buildBody() {
    final reports = _reports;
    if (_loading && reports == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (reports == null || reports.isEmpty) {
      return const _EmptyState();
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      itemCount: reports.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final report = reports[index];
        return Dismissible(
          key: ValueKey<String>(report.id),
          direction: DismissDirection.endToStart,
          background: const _DeleteBackground(),
          confirmDismiss: (direction) => _confirmDelete(report),
          onDismissed: (direction) => _deleteReport(report),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              title: Text(report.title),
              subtitle: Text(_subtitleFor(report)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete report',
                    onPressed: () async {
                      if (await _confirmDelete(report)) {
                        await _deleteReport(report);
                      }
                    },
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () => _openEditor(report),
            ),
          ),
        );
      },
    );
  }
}

/// Dialog for entering the inspector's name and group. Pops the edited
/// [InspectorProfile], or null when cancelled.
class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({
    required this.title,
    required this.initial,
    this.description,
  });

  final String title;
  final String? description;
  final InspectorProfile initial;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _groupController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initial.name);
    _groupController = TextEditingController(
      text: widget.initial.group.trim().isEmpty
          ? defaultGroup
          : widget.initial.group,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _groupController.dispose();
    super.dispose();
  }

  void _save() {
    final group = _groupController.text.trim();
    Navigator.of(context).pop(
      InspectorProfile(
        name: _nameController.text.trim(),
        group: group.isEmpty ? defaultGroup : group,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = widget.description;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (description != null) ...[
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Your name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _groupController,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              onSubmitted: (value) => _save(),
              decoration: const InputDecoration(labelText: 'Group'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.assignment_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('No reports yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Tap “New report” to start your first inspection report.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
