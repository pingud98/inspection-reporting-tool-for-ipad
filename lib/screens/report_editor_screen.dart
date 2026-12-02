import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/report.dart';
import '../services/docx_exporter.dart';
import '../services/report_store.dart';
import '../services/share_service.dart';
import '../widgets/branded_title.dart';
import 'annotate_photo_screen.dart';

/// Edits one inspection report following the EP Word template: visit details,
/// context, one observation section per topic (each with its own photos),
/// actions, and the documentation/traceability block.
///
/// Every field autosaves (debounced) and photos can be taken, picked from the
/// library and annotated with a pencil.
class ReportEditorScreen extends StatefulWidget {
  const ReportEditorScreen({
    super.key,
    required this.report,
    required this.store,
  });

  final Report report;
  final ReportStore store;

  @override
  State<ReportEditorScreen> createState() => _ReportEditorScreenState();
}

class _ReportEditorScreenState extends State<ReportEditorScreen> {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');
  static const _debounceDelay = Duration(milliseconds: 600);

  final ImagePicker _imagePicker = ImagePicker();

  // --- Header / traceability ---
  late final TextEditingController _inspectorController;
  late final TextEditingController _groupController;
  late final TextEditingController _dateController;
  late final TextEditingController _experimentController;
  late final TextEditingController _locationController;
  late final TextEditingController _participantsController;
  late final TextEditingController _contextController;
  late final TextEditingController _actionsNotesController;
  late final TextEditingController _referenceNumberController;
  late final TextEditingController _edmsNumberController;
  late final TextEditingController _distributionController;
  late final TextEditingController _referenceDocumentsController;
  late final TextEditingController _safetyRulesController;

  // --- Dynamic lists, keyed by section / action / photo id ---
  final Map<String, TextEditingController> _sectionTypeControllers = {};
  final Map<String, TextEditingController> _sectionNotesControllers = {};
  final Map<String, TextEditingController> _actionDescriptionControllers = {};
  final Map<String, TextEditingController> _actionResponsibleControllers = {};
  final Map<String, TextEditingController> _actionDeadlineControllers = {};
  final Map<String, TextEditingController> _captionControllers = {};

  Timer? _debounce;
  DateTime _date = DateTime.now();
  VisitType _visitType = VisitType.initial;
  bool _busy = false;
  bool _exporting = false;

  /// True while the last save attempt failed; shows a banner with Retry.
  bool _saveFailed = false;

  /// Flushes pending edits when the app is backgrounded, the tab is hidden or
  /// the page is about to be closed (the debounce would otherwise lose them).
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final report = widget.report;
    _date = report.date;
    _visitType = report.visitType;
    _inspectorController = TextEditingController(text: report.inspector);
    _groupController = TextEditingController(text: report.group);
    _dateController = TextEditingController(text: _dateFormat.format(_date));
    _experimentController = TextEditingController(text: report.experiment);
    _locationController = TextEditingController(text: report.location);
    _participantsController = TextEditingController(text: report.participants);
    _contextController = TextEditingController(text: report.context);
    _actionsNotesController = TextEditingController(text: report.actionsNotes);
    _referenceNumberController =
        TextEditingController(text: report.referenceNumber);
    _edmsNumberController = TextEditingController(text: report.edmsNumber);
    _distributionController = TextEditingController(text: report.distribution);
    _referenceDocumentsController =
        TextEditingController(text: report.referenceDocuments);
    _safetyRulesController = TextEditingController(text: report.safetyRules);

    for (final controller in _fieldControllers) {
      controller.addListener(_onFieldChanged);
    }
    _lifecycle = AppLifecycleListener(
      onInactive: _flush,
      onHide: _flush,
      onPause: _flush,
    );
  }

  void _flush() {
    if (_debounce != null) unawaited(_saveNow());
  }

  /// Every controller that participates in autosave (the date field is
  /// read-only and updated explicitly).
  List<TextEditingController> get _fieldControllers => [
        _inspectorController,
        _groupController,
        _experimentController,
        _locationController,
        _participantsController,
        _contextController,
        _actionsNotesController,
        _referenceNumberController,
        _edmsNumberController,
        _distributionController,
        _referenceDocumentsController,
        _safetyRulesController,
      ];

  Iterable<TextEditingController> get _allControllers => [
        ..._fieldControllers,
        _dateController,
        ..._sectionTypeControllers.values,
        ..._sectionNotesControllers.values,
        ..._actionDescriptionControllers.values,
        ..._actionResponsibleControllers.values,
        ..._actionDeadlineControllers.values,
        ..._captionControllers.values,
      ];

  @override
  void dispose() {
    _lifecycle.dispose();
    _debounce?.cancel();
    // Save synchronously-applied values; the store write itself is async.
    _applyToReport();
    unawaited(widget.store.save(widget.report).catchError((Object _) {}));

    for (final controller in _allControllers) {
      controller.removeListener(_onFieldChanged);
      controller.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Saving
  // ---------------------------------------------------------------------------

  void _onFieldChanged() {
    // Keep the model in sync so derived text (headings, helpers) stays live.
    _applyToReport();
    if (mounted) setState(() {});
    _debounce?.cancel();
    _debounce = Timer(_debounceDelay, () {
      unawaited(_saveNow());
    });
  }

  /// Copies the text fields into [ReportEditorScreen.report] and persists it.
  /// Returns false (and shows a "Not saved" banner) if storage failed.
  Future<bool> _saveNow() async {
    _debounce?.cancel();
    _debounce = null;
    _applyToReport();
    try {
      await widget.store.save(widget.report);
      if (_saveFailed && mounted) setState(() => _saveFailed = false);
      return true;
    } catch (error) {
      if (mounted) {
        if (!_saveFailed) _showError('Not saved — storage error', error);
        setState(() => _saveFailed = true);
      }
      return false;
    }
  }

  void _applyToReport() {
    final report = widget.report;
    report.inspector = _inspectorController.text;
    report.group = _groupController.text;
    report.date = _date;
    report.experiment = _experimentController.text;
    report.location = _locationController.text;
    report.participants = _participantsController.text;
    report.visitType = _visitType;
    report.context = _contextController.text;
    report.actionsNotes = _actionsNotesController.text;
    report.referenceNumber = _referenceNumberController.text;
    report.edmsNumber = _edmsNumberController.text;
    report.distribution = _distributionController.text;
    report.referenceDocuments = _referenceDocumentsController.text;
    report.safetyRules = _safetyRulesController.text;

    for (final section in report.sections) {
      final typeController = _sectionTypeControllers[section.id];
      if (typeController != null) section.type = typeController.text;
      final notesController = _sectionNotesControllers[section.id];
      if (notesController != null) section.notes = notesController.text;
      for (final photo in section.photos) {
        final captionController = _captionControllers[photo.id];
        if (captionController != null) photo.caption = captionController.text;
      }
    }

    for (final action in report.actions) {
      final descriptionController = _actionDescriptionControllers[action.id];
      if (descriptionController != null) {
        action.description = descriptionController.text;
      }
      final responsibleController = _actionResponsibleControllers[action.id];
      if (responsibleController != null) {
        action.responsible = responsibleController.text;
      }
      final deadlineController = _actionDeadlineControllers[action.id];
      if (deadlineController != null) {
        action.customDeadline = deadlineController.text;
      }
    }
  }

  /// Returns the controller for [id], creating it (with the autosave
  /// listener) the first time it is needed.
  TextEditingController _controllerFor(
    Map<String, TextEditingController> map,
    String id,
    String text,
  ) {
    return map.putIfAbsent(id, () {
      final controller = TextEditingController(text: text);
      controller.addListener(_onFieldChanged);
      return controller;
    });
  }

  void _disposeController(
    Map<String, TextEditingController> map,
    String id,
  ) {
    final controller = map.remove(id);
    if (controller == null) return;
    controller.removeListener(_onFieldChanged);
    controller.dispose();
  }

  TextEditingController _sectionTypeController(ObservationSection section) =>
      _controllerFor(_sectionTypeControllers, section.id, section.type);

  TextEditingController _sectionNotesController(ObservationSection section) =>
      _controllerFor(_sectionNotesControllers, section.id, section.notes);

  TextEditingController _actionDescriptionController(ActionItem action) =>
      _controllerFor(
        _actionDescriptionControllers,
        action.id,
        action.description,
      );

  TextEditingController _actionResponsibleController(ActionItem action) =>
      _controllerFor(
        _actionResponsibleControllers,
        action.id,
        action.responsible,
      );

  TextEditingController _actionDeadlineController(ActionItem action) =>
      _controllerFor(
        _actionDeadlineControllers,
        action.id,
        action.customDeadline,
      );

  TextEditingController _captionController(ReportPhoto photo) =>
      _controllerFor(_captionControllers, photo.id, photo.caption);

  // ---------------------------------------------------------------------------
  // Date
  // ---------------------------------------------------------------------------

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _dateController.text = _dateFormat.format(picked);
    });
    await _saveNow();
  }

  // ---------------------------------------------------------------------------
  // Observation sections
  // ---------------------------------------------------------------------------

  void _addSection(String type) {
    setState(() {
      widget.report.sections.add(ObservationSection(id: newId(), type: type));
    });
    unawaited(_saveNow());
  }

  void _moveSection(int index, int delta) {
    final sections = widget.report.sections;
    final target = index + delta;
    if (target < 0 || target >= sections.length) return;
    setState(() {
      final section = sections.removeAt(index);
      sections.insert(target, section);
    });
    unawaited(_saveNow());
  }

  Future<void> _deleteSection(ObservationSection section) async {
    final hasContent =
        section.notes.trim().isNotEmpty || section.photos.isNotEmpty;
    if (hasContent) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete section?'),
          content: Text(
            '“${section.heading}”, its notes and its photos will be removed '
            'from this report.',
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
      if (confirmed != true || !mounted) return;
    }

    widget.report.sections.removeWhere((s) => s.id == section.id);
    _disposeController(_sectionTypeControllers, section.id);
    _disposeController(_sectionNotesControllers, section.id);
    for (final photo in section.photos) {
      _disposeController(_captionControllers, photo.id);
    }
    if (mounted) setState(() {});

    _applyToReport();
    try {
      await widget.store.saveThenDeleteImages(widget.report, [
        for (final photo in section.photos) ...[
          photo.id,
          if (photo.annotatedId != null) photo.annotatedId!,
        ],
      ]);
    } catch (error) {
      _showSaveError('Could not delete section', error);
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _addAction() {
    setState(() {
      widget.report.actions.add(ActionItem(id: newId()));
    });
    unawaited(_saveNow());
  }

  Future<void> _deleteAction(ActionItem action) async {
    widget.report.actions.removeWhere((a) => a.id == action.id);
    _disposeController(_actionDescriptionControllers, action.id);
    _disposeController(_actionResponsibleControllers, action.id);
    _disposeController(_actionDeadlineControllers, action.id);
    if (mounted) setState(() {});
    await _saveNow();
  }

  // ---------------------------------------------------------------------------
  // Photos
  // ---------------------------------------------------------------------------

  Future<void> _addPhotos(
    ObservationSection section, {
    required bool takePhoto,
  }) async {
    if (_busy) return;
    final List<XFile> files;
    try {
      if (takePhoto) {
        final file = await _imagePicker.pickImage(
          source: ImageSource.camera,
          maxWidth: 2400,
          imageQuality: 85,
        );
        files = file == null ? const [] : [file];
      } else {
        files = await _imagePicker.pickMultiImage(
          maxWidth: 2400,
          imageQuality: 85,
        );
      }
    } catch (error) {
      _showError('Could not pick image', error);
      return;
    }
    if (files.isEmpty) return;
    if (!mounted) return;

    setState(() => _busy = true);
    try {
      for (final file in files) {
        final bytes = await file.readAsBytes();
        final id = await widget.store.putImage(bytes);
        section.photos.add(ReportPhoto(id: id));
      }
      await _saveNow();
    } catch (error) {
      _showError('Could not add photo', error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _drawOnPhoto(ReportPhoto photo) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await widget.store.getImage(photo.displayId);
      if (bytes == null) {
        _showError('Could not open photo', null);
        return;
      }
      if (!mounted) return;
      final result = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute<Uint8List>(
          builder: (context) => AnnotatePhotoScreen(imageBytes: bytes),
        ),
      );
      if (result == null) return;

      final previousAnnotatedId = photo.annotatedId;
      final newAnnotatedId = await widget.store.putImage(result);
      photo.annotatedId = newAnnotatedId;
      _applyToReport();
      try {
        // Old drawing is deleted only after the report points at the new one.
        await widget.store.saveThenDeleteImages(
          widget.report,
          [?previousAnnotatedId],
        );
      } catch (_) {
        photo.annotatedId = previousAnnotatedId;
        rethrow;
      }
    } catch (error) {
      _showSaveError('Could not save drawing', error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeDrawing(ReportPhoto photo) async {
    final annotatedId = photo.annotatedId;
    if (annotatedId == null) return;
    photo.annotatedId = null;
    _applyToReport();
    try {
      await widget.store.saveThenDeleteImages(widget.report, [annotatedId]);
    } catch (error) {
      photo.annotatedId = annotatedId;
      _showSaveError('Could not remove drawing', error);
    }
    if (mounted) setState(() {});
  }

  Future<void> _deletePhoto(
    ObservationSection section,
    ReportPhoto photo,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete photo?'),
        content: const Text(
          'The photo, its description and any drawing will be removed from '
          'this report.',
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
    if (confirmed != true || !mounted) return;

    final controller = _captionControllers.remove(photo.id);
    controller?.removeListener(_onFieldChanged);
    section.photos.removeWhere((p) => p.id == photo.id);
    if (mounted) setState(() {});
    _applyToReport();
    try {
      await widget.store.saveThenDeleteImages(widget.report, [
        photo.id,
        if (photo.annotatedId != null) photo.annotatedId!,
      ]);
    } catch (error) {
      _showSaveError('Could not delete photo', error);
    }
    controller?.dispose();
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  Future<void> _exportAndEmail() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    // Export even if saving failed: the export is then the only copy, which is
    // exactly what the "not saved" banner tells the user to make.
    await _saveNow();
    if (!mounted) return;

    // Step 1: build the document (can take a few seconds with many photos).
    var progressShown = false;
    ExportedDocx? doc;
    Object? failure;
    try {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const _ExportProgressDialog(),
      );
      progressShown = true;
      doc = await exportDocx(widget.report, widget.store);
    } catch (error) {
      failure = error;
    } finally {
      if (progressShown && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (mounted) setState(() => _exporting = false);
    }
    if (!mounted) return;
    if (failure != null || doc == null) {
      _showError('Could not export report', failure);
      return;
    }

    // Step 2: Safari only allows the Share sheet / downloads in direct
    // response to a tap, so ask for a second tap once the file is ready.
    final ready = doc;
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.description_outlined),
        title: const Text('Report ready'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ready.fileName),
            if (ready.missingPhotos.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${ready.missingPhotos.length} photo(s) could not be included '
                '(marked in the document): ${ready.missingPhotos.join('; ')}',
                style: TextStyle(color: Theme.of(dialogContext).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.email_outlined),
            label: const Text('Send by email'),
            onPressed: () {
              // Start sharing synchronously inside the tap handler.
              final future = ShareService.shareReport(widget.report, ready);
              Navigator.of(dialogContext).pop(true);
              _handleShareResult(future);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _handleShareResult(Future<ShareOutcome> future) async {
    try {
      final outcome = await future;
      if (outcome == ShareOutcome.downloaded && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 6),
            content: Text('Saved to Downloads — open the Files app to email it'),
          ),
        );
      }
    } catch (error) {
      _showError('Could not share report', error);
    }
  }

  /// For failures of [ReportStore.saveThenDeleteImages]: if the report could
  /// not be saved, raise the persistent "not saved" banner too.
  void _showSaveError(String message, Object error) {
    _showError(message, error);
    if (mounted) setState(() => _saveFailed = true);
  }

  void _showError(String message, Object? error) {
    if (!mounted) return;
    final detail = error == null ? '' : ': $error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$message$detail')));
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) unawaited(_saveNow());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const BrandedTitle('Safety visit report'),
          actions: [
            IconButton(
              onPressed: _exporting ? null : _exportAndEmail,
              icon: const Icon(Icons.email_outlined),
              tooltip: 'Export & email',
            ),
          ],
        ),
        body: Column(
          children: [
            if (_busy || _exporting)
              const LinearProgressIndicator(minHeight: 2),
            if (_saveFailed)
              MaterialBanner(
                leading: const Icon(Icons.warning_amber_rounded),
                content: const Text(
                  'Changes are NOT saved on this iPad (storage error). '
                  'Export the report now to keep a copy.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => unawaited(_saveNow()),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 64),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      _buildDocumentationSection(),
                      const SizedBox(height: 28),
                      ..._buildVisitSection(),
                      const SizedBox(height: 28),
                      ..._buildContextSection(),
                      const SizedBox(height: 28),
                      ..._buildObservationsSection(),
                      const SizedBox(height: 28),
                      ..._buildActionsSection(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(title, style: Theme.of(context).textTheme.titleLarge);
  }

  String _titlePreview() {
    final subject = _experimentController.text.trim();
    if (subject.isEmpty) return 'Report title: “Safety visit SUMMARY”';
    return 'Report title: “$subject: safety visit SUMMARY”';
  }

  List<Widget> _buildVisitSection() {
    return [
      _sectionTitle('Visit'),
      const SizedBox(height: 12),
      TextField(
        controller: _experimentController,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'Experiment / Lab / equipment',
          helperText: _titlePreview(),
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _locationController,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Location',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _dateController,
        readOnly: true,
        showCursor: false,
        onTap: _pickDate,
        decoration: const InputDecoration(
          labelText: 'Date',
          border: OutlineInputBorder(),
          suffixIcon: Icon(Icons.calendar_today_outlined),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _participantsController,
        minLines: 2,
        maxLines: 6,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Participants',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
    ];
  }

  List<Widget> _buildContextSection() {
    return [
      _sectionTitle('Context'),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<VisitType>(
          segments: [
            for (final type in VisitType.values)
              ButtonSegment<VisitType>(
                value: type,
                label: Text(type.label),
              ),
          ],
          selected: {_visitType},
          showSelectedIcon: false,
          onSelectionChanged: (selection) {
            setState(() => _visitType = selection.first);
            _onFieldChanged();
          },
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _contextController,
        minLines: 4,
        maxLines: 12,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Context',
          hintText:
              'When was the visit performed and why? Initial or follow-up '
              'visit; which lab, project or prototype it relates to.',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
    ];
  }

  List<Widget> _buildObservationsSection() {
    final theme = Theme.of(context);
    final sections = widget.report.sections;
    return [
      _sectionTitle('Observations'),
      const SizedBox(height: 12),
      if (sections.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'No observation sections yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (var index = 0; index < sections.length; index++) ...[
        _buildSectionCard(sections[index], index),
        const SizedBox(height: 12),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: _buildAddSectionButton(),
      ),
    ];
  }

  Widget _buildAddSectionButton() {
    return MenuAnchor(
      builder: (context, controller, child) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.add),
        label: const Text('Add observation section'),
      ),
      menuChildren: [
        for (final type in observationTypes)
          MenuItemButton(
            onPressed: () => _addSection(type),
            child: Text(type),
          ),
        const Divider(height: 1),
        MenuItemButton(
          onPressed: () => _addSection('Other'),
          child: const Text('Other…'),
        ),
      ],
    );
  }

  Widget _buildSectionCard(ObservationSection section, int index) {
    final theme = Theme.of(context);
    final sections = widget.report.sections;
    final typeController = _sectionTypeController(section);
    final notesController = _sectionNotesController(section);
    return Card(
      key: ValueKey<String>(section.id),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    section.heading,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: index == 0 ? null : () => _moveSection(index, -1),
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Move section up',
                ),
                IconButton(
                  onPressed: index == sections.length - 1
                      ? null
                      : () => _moveSection(index, 1),
                  icon: const Icon(Icons.arrow_downward),
                  tooltip: 'Move section down',
                ),
                IconButton(
                  onPressed: () => _deleteSection(section),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete section',
                  color: theme.colorScheme.error,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: typeController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Type',
                border: const OutlineInputBorder(),
                suffixIcon: PopupMenuButton<String>(
                  tooltip: 'Suggested types',
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (value) => typeController.text = value,
                  itemBuilder: (context) => [
                    for (final type in observationTypes)
                      PopupMenuItem<String>(value: type, child: Text(type)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: notesController,
              minLines: 3,
              maxLines: 12,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes',
                hintText: 'General remarks for this section',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.tonalIcon(
                  onPressed:
                      _busy ? null : () => _addPhotos(section, takePhoto: true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Take photo'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _addPhotos(section, takePhoto: false),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Add from library'),
                ),
              ],
            ),
            if (section.photos.isNotEmpty) ...[
              const SizedBox(height: 16),
              _buildPhotoGrid(section),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoGrid(ObservationSection section) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 16.0;
        const targetWidth = 280.0;
        final available = constraints.maxWidth;
        final columns = available <= targetWidth
            ? 1
            : (available / targetWidth).floor();
        final tileWidth = (available - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final photo in section.photos)
              SizedBox(
                width: tileWidth,
                child: _PhotoCard(
                  key: ValueKey<String>(photo.id),
                  photo: photo,
                  store: widget.store,
                  captionController: _captionController(photo),
                  enabled: !_busy,
                  onDraw: () => _drawOnPhoto(photo),
                  onRemoveDrawing: () => _removeDrawing(photo),
                  onDelete: () => _deletePhoto(section, photo),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _buildActionsSection() {
    final theme = Theme.of(context);
    final actions = widget.report.actions;
    return [
      _sectionTitle('Actions'),
      const SizedBox(height: 12),
      TextField(
        controller: _actionsNotesController,
        minLines: 2,
        maxLines: 8,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Notes',
          hintText:
              'Actions not already covered above, or ones you want to highlight',
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
      if (actions.isNotEmpty) const SizedBox(height: 16),
      for (var index = 0; index < actions.length; index++) ...[
        _buildActionCard(actions[index], index),
        const SizedBox(height: 12),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: _addAction,
          icon: const Icon(Icons.add),
          label: const Text('Add action'),
        ),
      ),
      if (actions.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'No actions yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
  }

  Widget _buildActionCard(ActionItem action, int index) {
    final theme = Theme.of(context);
    final descriptionController = _actionDescriptionController(action);
    final responsibleController = _actionResponsibleController(action);
    final deadlineController = _actionDeadlineController(action);
    return Card(
      key: ValueKey<String>(action.id),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Action ${index + 1}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: () => _deleteAction(action),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete action',
                  color: theme.colorScheme.error,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: descriptionController,
              minLines: 2,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Action',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: responsibleController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Responsible',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<DeadlineKind>(
              key: ValueKey<String>('deadline-${action.id}'),
              initialValue: action.deadlineKind,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Deadline',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final kind in DeadlineKind.values)
                  DropdownMenuItem<DeadlineKind>(
                    value: kind,
                    child: Text(kind.label),
                  ),
              ],
              onChanged: (kind) {
                if (kind == null) return;
                action.deadlineKind = kind;
                _onFieldChanged();
              },
            ),
            if (action.deadlineKind == DeadlineKind.twoWeeks)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 12),
                child: Text(
                  'Deadline: '
                  '${widget.report.deadlineText(action, _dateFormat.format)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (action.deadlineKind == DeadlineKind.custom) ...[
              const SizedBox(height: 16),
              TextField(
                controller: deadlineController,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Custom deadline',
                  hintText: 'e.g. 30/06/2026',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentationSection() {
    final theme = Theme.of(context);
    return ExpansionTile(
      initiallyExpanded: true,
      maintainState: true,
      tilePadding: EdgeInsets.zero,
      // Top padding keeps the first field's floating label clear of the title.
      childrenPadding: const EdgeInsets.only(top: 12, bottom: 8),
      title: Text(
        'Documentation & traceability',
        style: theme.textTheme.titleLarge,
      ),
      subtitle: const Text(
        'Prepared by, EDMS N°, references, distribution',
      ),
      children: [
        TextField(
          controller: _inspectorController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Prepared by',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _groupController,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Group',
            helperText:
                'Shown as “${_inspectorController.text} '
                '(${_groupController.text})”',
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _referenceNumberController,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'N° de référence',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _edmsNumberController,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'EDMS N°',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _distributionController,
          minLines: 2,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Distribution',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _referenceDocumentsController,
          minLines: 2,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Reference documents',
            hintText: 'EDMS safety file folder, e.g. CERN-xxxxxxxxxxxx',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _safetyRulesController,
          minLines: 2,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Safety rules/codes',
            hintText: 'e.g. CERN Code C1 (electrical safety)',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

/// One photo tile: the image, its description and the photo actions.
class _PhotoCard extends StatefulWidget {
  const _PhotoCard({
    super.key,
    required this.photo,
    required this.store,
    required this.captionController,
    required this.enabled,
    required this.onDraw,
    required this.onRemoveDrawing,
    required this.onDelete,
  });

  final ReportPhoto photo;
  final ReportStore store;
  final TextEditingController captionController;
  final bool enabled;
  final VoidCallback onDraw;
  final VoidCallback onRemoveDrawing;
  final VoidCallback onDelete;

  @override
  State<_PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<_PhotoCard> {
  late Future<Uint8List?> _imageFuture;
  late String _imageId;

  @override
  void initState() {
    super.initState();
    _imageId = widget.photo.displayId;
    _imageFuture = widget.store.getImage(_imageId);
  }

  @override
  void didUpdateWidget(covariant _PhotoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.photo.displayId != _imageId) {
      _imageId = widget.photo.displayId;
      _imageFuture = widget.store.getImage(_imageId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final photo = widget.photo;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: FutureBuilder<Uint8List?>(
                  future: _imageFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final bytes = snapshot.data;
                    if (bytes == null) {
                      return Center(
                        child: Text(
                          'Image unavailable',
                          style: theme.textTheme.bodySmall,
                        ),
                      );
                    }
                    return Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: widget.captionController,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'What does the photo show? Printed under the image',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: widget.enabled ? widget.onDraw : null,
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('Draw'),
                ),
                if (photo.annotatedId != null)
                  TextButton.icon(
                    onPressed: widget.enabled ? widget.onRemoveDrawing : null,
                    icon: const Icon(Icons.layers_clear_outlined, size: 18),
                    label: const Text('Remove drawing'),
                  ),
                IconButton(
                  onPressed: widget.enabled ? widget.onDelete : null,
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete photo',
                  color: theme.colorScheme.error,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportProgressDialog extends StatelessWidget {
  const _ExportProgressDialog();

  @override
  Widget build(BuildContext context) {
    return const PopScope<void>(
      canPop: false,
      child: AlertDialog(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 20),
            Flexible(child: Text('Preparing report…')),
          ],
        ),
      ),
    );
  }
}
