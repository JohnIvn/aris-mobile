import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final themeService = ThemeScope.of(context);
    final prefs = AppPreferencesScope.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        title: const Text(
          'Settings',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          _sectionHeader(colors, 'APPEARANCE'),
          _groupedSection(colors, [
            _pickerRow(
              colors,
              icon: Icons.palette_outlined,
              title: 'Color Mode',
              value: themeService.mode.label,
              onTap: () => _showPickerSheet<PaletteMode>(
                context,
                colors: colors,
                title: 'Color Mode',
                options: PaletteMode.values,
                selected: themeService.mode,
                labelOf: (m) => m.label,
                descriptionOf: (m) => m.description,
                onSelected: themeService.setMode,
              ),
            ),
            _paletteRow(colors),
          ]),
          const SizedBox(height: 20),
          _sectionHeader(colors, 'SUBMISSIONS'),
          _groupedSection(colors, [
            _pickerRow(
              colors,
              icon: Icons.calendar_today_outlined,
              title: 'Default Period',
              value: prefs.defaultDtrPeriod.label,
              onTap: () => _showPickerSheet<DefaultDtrPeriod>(
                context,
                colors: colors,
                title: 'Default DTR / AR Period',
                options: DefaultDtrPeriod.values,
                selected: prefs.defaultDtrPeriod,
                labelOf: (p) => p.label,
                descriptionOf: (p) => p.description,
                onSelected: prefs.setDefaultDtrPeriod,
              ),
            ),
            _switchRow(
              colors,
              icon: Icons.video_call_outlined,
              title: 'Auto-fill AR from Meet',
              value: prefs.autoFillArFromMeet,
              onChanged: prefs.setAutoFillArFromMeet,
            ),
          ]),
          _sectionFooter(
            colors,
            'Automatically sync Google Meet sessions when opening Accomplishment Report Submit.',
          ),
          const SizedBox(height: 20),
          _sectionHeader(colors, 'EXPORTS'),
          _groupedSection(colors, [
            _pickerRow(
              colors,
              icon: Icons.description_outlined,
              title: 'Default Format',
              value: prefs.defaultExportFormat.label,
              onTap: () => _showPickerSheet<DefaultExportFormat>(
                context,
                colors: colors,
                title: 'Default Export Format',
                options: DefaultExportFormat.values,
                selected: prefs.defaultExportFormat,
                labelOf: (f) => f.label,
                descriptionOf: (f) => f.description,
                onSelected: prefs.setDefaultExportFormat,
              ),
            ),
            _switchRow(
              colors,
              icon: Icons.schedule_outlined,
              title: 'Timestamp in Filename',
              value: prefs.includeTimestampInFilename,
              onChanged: prefs.setIncludeTimestampInFilename,
            ),
          ]),
          _sectionFooter(
            colors,
            'Appending a timestamp prevents overwriting earlier DTR or AR exports.',
          ),
          const SizedBox(height: 20),
          _sectionHeader(colors, 'NOTIFICATIONS'),
          _groupedSection(colors, [
            _switchRow(
              colors,
              icon: Icons.forward_to_inbox_outlined,
              title: 'Stage Forwarded',
              value: prefs.notifyStageForwarded,
              onChanged: prefs.setNotifyStageForwarded,
            ),
            _switchRow(
              colors,
              icon: Icons.assignment_return_outlined,
              title: 'Returned & Rejected',
              value: prefs.notifyReturnedRejected,
              onChanged: prefs.setNotifyReturnedRejected,
            ),
            _switchRow(
              colors,
              icon: Icons.verified_outlined,
              title: 'Fully Approved',
              value: prefs.notifyFinalApproved,
              onChanged: prefs.setNotifyFinalApproved,
            ),
            _switchRow(
              colors,
              icon: Icons.payments_outlined,
              title: 'Payroll Updates',
              value: prefs.notifyPayroll,
              onChanged: prefs.setNotifyPayroll,
            ),
            _switchRow(
              colors,
              icon: Icons.event_available_outlined,
              title: 'Cutoff Reminders',
              value: prefs.notifyCutoffReminders,
              onChanged: prefs.setNotifyCutoffReminders,
            ),
            _switchRow(
              colors,
              icon: Icons.fingerprint_outlined,
              title: 'Missing Biometric Punch',
              value: prefs.notifyAttendance,
              onChanged: prefs.setNotifyAttendance,
            ),
            _switchRow(
              colors,
              icon: Icons.volume_up_outlined,
              title: 'Sound Effects',
              value: prefs.soundEffects,
              onChanged: prefs.setSoundEffects,
            ),
          ]),
          _sectionFooter(
            colors,
            'Choose which categories appear in your Notifications feed and whether alerts play a sound.',
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(AppColors colors, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Text(
        title,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _sectionFooter(AppColors colors, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Text(
        text,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 12,
          height: 1.35,
        ),
      ),
    );
  }

  Widget _groupedSection(AppColors colors, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 58,
                color: colors.border.withValues(alpha: 0.65),
              ),
            children[i],
          ],
        ],
      ),
    );
  }

  Widget _themedIcon(AppColors colors, IconData icon) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 18, color: colors.accentActive),
    );
  }

  Widget _pickerRow(
    AppColors colors, {
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _themedIcon(colors, icon),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13.5,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _switchRow(
    AppColors colors, {
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          _themedIcon(colors, icon),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colors.text,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            value: value,
            activeTrackColor: colors.accentActive,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _paletteRow(AppColors colors) {
    final dots = [
      colors.accent,
      colors.success,
      colors.warning,
      colors.error,
      colors.info,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          _themedIcon(colors, Icons.color_lens_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Palette',
              style: TextStyle(
                color: colors.text,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < dots.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: dots[i],
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showPickerSheet<T>(
    BuildContext context, {
    required AppColors colors,
    required String title,
    required List<T> options,
    required T selected,
    required String Function(T) labelOf,
    required String Function(T) descriptionOf,
    required Future<void> Function(T) onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  title,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _sheetOption(
                    colors,
                    label: labelOf(options[i]),
                    description: descriptionOf(options[i]),
                    selected: options[i] == selected,
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await onSelected(options[i]);
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sheetOption(
    AppColors colors, {
    required String label,
    required String description,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? colors.accent.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? colors.accentActive.withValues(alpha: 0.55)
                  : colors.border.withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.circle_outlined,
                color: selected
                    ? colors.accentActive
                    : colors.textSecondary.withValues(alpha: 0.6),
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
