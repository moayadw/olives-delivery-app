import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../providers/office_providers.dart';
import '../widgets/common.dart';

/// Live tracking: the latest position of each driver (last 2 hours), refreshed every 30 s by
/// [LiveProvider]. Each driver opens in Google Maps.
/// TODO(Phase 4): replace the list with an in-app map (google_maps_flutter / flutter_map).
class LiveMapPage extends StatelessWidget {
  const LiveMapPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<LiveProvider>();
    return AsyncBody(
      busy: p.busy,
      error: p.error,
      hasData: p.updatedAt != null,
      onRetry: p.load,
      child: RefreshIndicator(
        onRefresh: p.load,
        child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text('Updated ${dateTimeText(p.updatedAt)} · refreshes every 30 s',
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          SectionCard(
            title: 'Drivers on the road',
            children: p.positions.isEmpty
                ? [const Text('No driver positions in the last 2 hours.')]
                : [
                    for (final l in p.positions)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.location_on, color: Colors.red),
                        title: Text(l.driverName),
                        subtitle: Text('${l.tripNo ?? 'No active trip'} · ${dateTimeText(l.recordedAt)}'),
                        trailing: IconButton(
                          tooltip: 'Open in Google Maps',
                          icon: const Icon(Icons.map_outlined),
                          onPressed: () => launchUrl(
                            Uri.parse('https://www.google.com/maps/search/?api=1&query=${l.lat},${l.lng}'),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                      ),
                  ],
          ),
        ]),
      ),
    );
  }
}
