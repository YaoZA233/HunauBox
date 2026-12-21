import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';

import '../utils/course_color_utils.dart';

/// A compact, readable detail sheet shared by the weekly and daily timetable.
class CourseDetailSheet extends StatelessWidget {
  const CourseDetailSheet({
    super.key,
    required this.course,
    required this.dateLabel,
    required this.timeLabel,
    this.adjustmentLabel,
    this.adjustmentNote,
    this.onAdjust,
  });

  final CourseModel course;
  final String dateLabel;
  final String timeLabel;
  final String? adjustmentLabel;
  final String? adjustmentNote;
  final VoidCallback? onAdjust;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = CourseColorUtils.getColorForCourse(course.name);

    return SizedBox(
      width: MediaQuery.sizeOf(context).width,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.onSurfaceVariant.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 4,
                    height: 48,
                    margin: const EdgeInsets.only(right: 14, top: 2),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          course.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          dateLabel,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: .52),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: _DetailRow(
                  icon: Icons.schedule_rounded,
                  label: timeLabel,
                  prominent: true,
                ),
              ),
              const SizedBox(height: 14),
              _DetailRow(
                icon: Icons.location_on_outlined,
                label: course.classroom.trim().isEmpty
                    ? '教室暂未提供'
                    : course.classroom.trim(),
              ),
              const SizedBox(height: 12),
              _DetailRow(
                icon: Icons.person_outline_rounded,
                label: course.teacher.trim().isEmpty
                    ? '教师暂未提供'
                    : course.teacher.trim(),
              ),
              if (adjustmentLabel != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer.withValues(alpha: .55),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DetailRow(
                        icon: Icons.edit_calendar_outlined,
                        label: adjustmentLabel!,
                      ),
                      if (adjustmentNote != null &&
                          adjustmentNote!.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          adjustmentNote!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (onAdjust != null) ...[
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: onAdjust,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('调整这次课程'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    this.prominent = false,
  });

  final IconData icon;
  final String label;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 19,
          color: prominent ? colors.primary : colors.onSurfaceVariant,
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: prominent ? colors.onSurface : colors.onSurfaceVariant,
              fontWeight: prominent ? FontWeight.w600 : null,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
