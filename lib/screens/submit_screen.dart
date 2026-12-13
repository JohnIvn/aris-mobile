import 'package:flutter/material.dart';

import '../stores/report_stores.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';
import 'ar_submit_screen.dart';
import 'dtr_submit_screen.dart';

class SubmitScreen extends StatefulWidget {
  const SubmitScreen({super.key});

  @override
  State<SubmitScreen> createState() => _SubmitScreenState();
}

class _SubmitScreenState extends State<SubmitScreen> {
  final _store = ReportsStore();

  @override
  void initState() {
    super.initState();
    if (_store.reports.isEmpty) _store.load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final colors = ThemeScope.colorsOf(context);
        final latest = _store.reports.isEmpty ? null : _store.reports.first;

        return Container(
          color: colors.canvas,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Text(
                'Submit',
                style: TextStyle(
                  color: colors.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose what you want to prepare and send for review.',
                style: TextStyle(color: colors.textSecondary),
              ),
              const SizedBox(height: 20),
              _choiceCard(
                colors,
                icon: Icons.access_time_rounded,
                title: 'DTR · Daily Time Record',
                description:
                    'Review biometric logs for a semi-monthly period and submit.',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DtrSubmitScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              _choiceCard(
                colors,
                icon: Icons.description_outlined,
                title: 'AR · Accomplishment Report',
                description:
                    'Sync Google Meet sessions or add courses, preview, and submit.',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ArSubmitScreen(),
                    ),
                  );
                },
              ),
              if (latest != null) ...[
                const SizedBox(height: 20),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LATEST PERIOD',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        latest.periodLabel,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'DTR: ${_store.dtrEntriesOf(latest).length} logged · AR: ${latest.arTaskTally > 0 ? 'Submitted' : 'Not yet submitted'}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_store.loading)
                const Padding(
                  padding: EdgeInsets.only(top: 28),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_store.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Text(
                    _store.error!,
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _choiceCard(
    AppColors colors, {
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback onTap,
  }) {
    return SectionCard(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.accentActive.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: colors.accentActive, size: 24),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: colors.text,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            description,
            style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
          ),
        ),
        trailing: Icon(Icons.chevron_right, color: colors.accentActive),
        onTap: onTap,
      ),
    );
  }
}
