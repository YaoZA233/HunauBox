import 'package:chilleast_core/chilleast_core.dart';
import 'package:flutter/material.dart';

class QuestionnaireStatePanel extends StatelessWidget {
  const QuestionnaireStatePanel({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: colors.primary),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant, height: 1.6),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

extension QuestionnaireItemUiExt on QuestionnaireItem {
  bool get isPending => !isSubmitted && !isExpired;
}

extension QuestionnaireQuestionUiExt on QuestionnaireQuestion {
  bool get isSupported =>
      stType == '1' || stType == '2' || stType == '4' || options.isNotEmpty;

  String get typeLabel => switch (stType) {
    '1' => '单选',
    '2' => '多选',
    '4' => isDate ? '日期' : (isPhone ? '数字' : '填空'),
    _ => options.isNotEmpty ? '选择' : '未知题型',
  };

  dynamic get initialAnswer {
    if (isMultiChoice) {
      return answer
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return answer;
  }

  bool isAnswered(dynamic value) {
    if (value is List) return value.isNotEmpty;
    return value != null && value.toString().trim().isNotEmpty;
  }
}

extension QuestionnaireDetailUiExt on QuestionnaireDetail {
  String? validate(Map<String, dynamic> answers) {
    for (final q in questions) {
      if (q.required && !q.isAnswered(answers[q.dm])) {
        return '请完成必填题：${q.title}';
      }
    }
    return null;
  }
}
