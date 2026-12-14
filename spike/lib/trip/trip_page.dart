import 'package:flutter/material.dart';

import '../l10n/gen/app_localizations.dart';
import '../plan/plan_page.dart' show PlanAction;
import '../storage/organizer.dart';
import 'trip_mode.dart';

/// 여행 모드 설정 화면. 다가오는(또는 지금 하고 있는) 여행 기간과 모을 폴더를 정한다.
class TripPage extends StatefulWidget {
  const TripPage({super.key, required this.trips, required this.organizer, this.initial});
  final TripStore trips;
  final Organizer organizer;
  final TripPlan? initial;

  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> {
  late TripPlan? _trip = widget.initial;
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _ymd(DateTime d) => '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDates(AppLocalizations l) async {
    final now = DateTime.now();
    final t = _trip;
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: t == null
          ? DateTimeRange(start: now, end: now.add(const Duration(days: 6)))
          : DateTimeRange(start: t.start, end: t.end),
      helpText: l.tripDates,
    );
    if (r == null) return;
    setState(() {
      if (_name.text.trim().isEmpty) _name.text = TripPlan.defaultName(r.start, l.tripWord);
      _trip = (t ?? TripPlan(name: _name.text.trim(), start: r.start, end: r.end))
          .copyWith(start: r.start, end: r.end, name: _name.text.trim(), enabled: true);
    });
    await _save();
  }

  Future<void> _save() async {
    final t = _trip;
    if (t == null) return;
    final name = _name.text.trim().isEmpty ? t.name : _name.text.trim();
    final saved = t.copyWith(name: name);
    await widget.trips.save(saved);
    if (mounted) setState(() => _trip = saved);
  }

  Future<void> _collectNow(AppLocalizations l) async {
    await _save();
    final t = _trip;
    if (t == null) return;
    setState(() => _busy = true);
    final r = await collectTrip(t, widget.trips, widget.organizer, interactive: true);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = !t.started(DateTime.now())
          ? l.tripNotStarted
          : r.needsFolder
              ? l.tripNeedsFolder
              : l.tripCollected(r.collected, t.folder);
    });
  }

  Future<void> _turnOff() async {
    await widget.trips.save(null);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = _trip;
    final scheme = Theme.of(context).colorScheme;
    final where = t == null
        ? ''
        : t.action == PlanAction.copyToPicked
            ? l.tripWherePicked(t.folder)
            : '${widget.organizer.appFolder}/${t.folder}';
    return Scaffold(
        appBar: AppBar(title: Text(l.tripTitle)),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(l.tripHint, style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.date_range),
              title: Text(l.tripDates),
              subtitle: Text(t == null ? l.tripPickDates : '${_ymd(t.start)} ~ ${_ymd(t.end)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickDates(l),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: l.tripName, border: const OutlineInputBorder()),
            onChanged: (_) => _save(),
          ),
          const SizedBox(height: 16),
          SegmentedButton<PlanAction>(
            segments: [
              ButtonSegment(value: PlanAction.copyToApp, label: Text(l.copyToAppFolder)),
              ButtonSegment(value: PlanAction.moveToApp, label: Text(l.moveToAppFolder)),
              ButtonSegment(value: PlanAction.copyToPicked, label: Text(l.copyToPickedFolder)),
            ],
            selected: {t?.action ?? PlanAction.copyToApp},
            onSelectionChanged: t == null ? null : (s) {
                    setState(() => _trip = t.copyWith(action: s.first));
                    _save();
                  },
          ),
          if (t != null) ...[
            const SizedBox(height: 12),
            Text(l.tripWhere(where), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(l.tripWhen, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.luggage),
              label: Text(l.tripCollectNow),
              onPressed: _busy ? null : () => _collectNow(l),
            ),
            if (_busy) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
            if (_result != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_result!)),
            const SizedBox(height: 8),
            TextButton(onPressed: _turnOff, child: Text(l.tripTurnOff)),
          ],
        ]),
    );
  }
}
