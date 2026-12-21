import 'package:flutter/material.dart';

/// Compact, unboxed controls for campus record pages.
class CampusRecordsHeading extends StatelessWidget {
  const CampusRecordsHeading({
    super.key,
    required this.title,
    this.caption,
    this.action,
  });

  final String title;
  final String? caption;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                if (caption case final caption?)
                  Text(
                    caption,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (action case final action?) ...[const SizedBox(width: 8), action],
        ],
      ),
    );
  }
}

class CampusRecordRow extends StatelessWidget {
  const CampusRecordRow({
    super.key,
    required this.title,
    required this.metadata,
    required this.onTap,
    this.status,
    this.leading,
    this.action,
  });

  final String title;
  final List<String> metadata;
  final VoidCallback? onTap;
  final Widget? status;
  final Widget? leading;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    return Column(
      children: [
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading case final leading?) ...[
                    leading,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        for (final line in metadata.where(
                          (line) => line.trim().isNotEmpty,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              line,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: c.onSurfaceVariant,
                                height: 1.45,
                              ),
                            ),
                          ),
                        if (status case final status?)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: status,
                          ),
                      ],
                    ),
                  ),
                  if (action case final action?)
                    action
                  else if (onTap != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 3),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Divider(height: 1, color: c.outlineVariant.withValues(alpha: .40)),
      ],
    );
  }
}

class CampusRecordStatus extends StatelessWidget {
  const CampusRecordStatus(this.label, {super.key, this.emphasized = true});
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = emphasized
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.circle,
          size: 6,
          color: emphasized ? theme.colorScheme.primary : color,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class CampusRecordsEmpty extends StatelessWidget {
  const CampusRecordsEmpty({
    super.key,
    required this.title,
    required this.description,
    this.action,
  });
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(height: 10),
            action,
          ],
        ],
      ),
    );
  }
}
