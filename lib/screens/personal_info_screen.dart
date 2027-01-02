import 'package:flutter/material.dart';

import '../services/auth_scope.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import '../widgets/section_card.dart';

class PersonalInfoScreen extends StatelessWidget {
  const PersonalInfoScreen({super.key});

  static String _s(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? '—' : s;
  }

  static String _date(Object? v) {
    final s = _s(v);
    return s.contains('T') ? s.split('T').first : s;
  }

  static String _cap(String s) =>
      s.isEmpty ? '—' : s[0].toUpperCase() + s.substring(1);

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    final user = AuthScope.of(context).user;
    final raw = user?.raw ?? const <String, dynamic>{};

    final name = user?.name ?? '';
    final email = user?.email;
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    final avatarUrl = user?.avatarUrl;

    final initialAvatar = Text(
      initial,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 28,
        fontWeight: FontWeight.w700,
      ),
    );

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
          'Personal Information',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.accentActive,
                    shape: BoxShape.circle,
                  ),
                  child: avatarUrl != null && avatarUrl.isNotEmpty
                      ? ClipOval(
                          child: Image.network(
                            avatarUrl,
                            width: 76,
                            height: 76,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => initialAvatar,
                          ),
                        )
                      : initialAvatar,
                ),
                const SizedBox(height: 10),
                Text(
                  _s(name),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (email != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    email,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionCard(
            title: 'Details',
            child: _infoRows(
              colors,
              [
                ('Name', _s(name)),
                ('Middle name', _s(raw['middlename'])),
                ('Username', _s(user?.username)),
                ('Role', _cap(user?.role ?? '')),
                ('Employee/Professor ID', _s(user?.employeeId)),
                ('Department', _s(user?.department)),
                ('Position', _s(user?.position)),
                ('Birthday', _date(raw['birthday'])),
                ('Age', _s(raw['age'])),
                (
                  'Gender',
                  _cap(_s(raw['gender']) == '—' ? '' : _s(raw['gender'])),
                ),
                ('Email', email ?? '—'),
              ],
              wrappable: const {'Department'},
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRows(
    AppColors colors,
    List<(String, String)> rows, {
    Set<String> wrappable = const {},
  }) {
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        children.add(
          Divider(
            height: 24,
            thickness: 1,
            color: colors.border.withValues(alpha: 0.5),
          ),
        );
      }
      final (label, value) = rows[i];
      final empty = value == '—';
      final canWrap = wrappable.contains(label);
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: canWrap ? 3 : 1,
                softWrap: canWrap,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: empty ? colors.textSecondary : colors.text,
                  fontSize: 13.5,
                  fontWeight: empty ? FontWeight.w400 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(children: children);
  }
}
