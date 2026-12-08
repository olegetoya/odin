import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';

class ProgressPage extends StatelessWidget {
  const ProgressPage(this.demo, {super.key});
  final bool demo;
  @override
  Widget build(BuildContext context) => Panel(
    'Lifetime progress',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          demo ? 'Level 2' : 'Level 1',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(demo ? '125 lifetime XP' : '0 lifetime XP'),
        const Divider(),
        Text(demo ? 'Report streak   3 days' : 'No completed reports.'),
      ],
    ),
  );
}
