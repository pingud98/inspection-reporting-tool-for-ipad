import 'package:material_ui/material_ui.dart';

import 'screens/report_list_screen.dart';
import 'services/report_store.dart';

void main() {
  // One store for the whole app: it opens IndexedDB lazily on first use.
  final store = ReportStore();
  runApp(InspectionReportsApp(store: store));
}

class InspectionReportsApp extends StatelessWidget {
  const InspectionReportsApp({super.key, required this.store});

  final ReportStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Inspection Reports',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: ReportListScreen(store: store),
    );
  }
}
