import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum StudyPeriodFilter {
  all,
  today,
  week,
}

class StudySubjectMetric {
  final String id;
  final String subjectName;
  final String category;
  final int minutesStudied;
  final int dailyGoalMinutes;
  final int completedSessions;
  final int quizScorePercent;
  final DateTime lastStudiedAt;

  const StudySubjectMetric({
    required this.id,
    required this.subjectName,
    required this.category,
    required this.minutesStudied,
    required this.dailyGoalMinutes,
    required this.completedSessions,
    required this.quizScorePercent,
    required this.lastStudiedAt,
  });

  StudySubjectMetric copyWith({
    String? id,
    String? subjectName,
    String? category,
    int? minutesStudied,
    int? dailyGoalMinutes,
    int? completedSessions,
    int? quizScorePercent,
    DateTime? lastStudiedAt,
  }) {
    return StudySubjectMetric(
      id: id ?? this.id,
      subjectName: subjectName ?? this.subjectName,
      category: category ?? this.category,
      minutesStudied: minutesStudied ?? this.minutesStudied,
      dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
      completedSessions: completedSessions ?? this.completedSessions,
      quizScorePercent: quizScorePercent ?? this.quizScorePercent,
      lastStudiedAt: lastStudiedAt ?? this.lastStudiedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'subject_name': subjectName,
      'category': category,
      'minutes_studied': minutesStudied,
      'daily_goal_minutes': dailyGoalMinutes,
      'completed_sessions': completedSessions,
      'quiz_score_percent': quizScorePercent,
      'last_studied_at': lastStudiedAt.toIso8601String(),
    };
  }
  double get goalProgress {
    if (dailyGoalMinutes <= 0) return 0.0;
    return minutesStudied / dailyGoalMinutes;
  }

  factory StudySubjectMetric.fromJson(Map<String, dynamic> json) {
    final parsedDate = DateTime.tryParse(json['last_studied_at']?.toString() ?? '');
    return StudySubjectMetric(
      id: json['id']?.toString() ?? '',
      subjectName: json['subject_name']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      minutesStudied: (json['minutes_studied'] as num?)?.toInt() ?? 0,
      dailyGoalMinutes: (json['daily_goal_minutes'] as num?)?.toInt() ?? 60,
      completedSessions: (json['completed_sessions'] as num?)?.toInt() ?? 0,
      quizScorePercent: (json['quiz_score_percent'] as num?)?.toInt() ?? 0,
      lastStudiedAt: parsedDate ?? DateTime.now(),
    );
  }
}

class StudyAnalyticsStore extends ChangeNotifier {
  static const String _storageKey = 'study_analytics_metrics_v1';

  final SharedPreferences _prefs;
  final SupabaseClient? _supabase;

  List<StudySubjectMetric> _metrics = [];
  StudyPeriodFilter _periodFilter = StudyPeriodFilter.all;
  bool _isSyncing = false;
  String? _lastSyncMessage;

  StudyAnalyticsStore({
    required SharedPreferences prefs,
    SupabaseClient? supabase,
  })  : _prefs = prefs,
        _supabase = supabase {
    _loadLocalMetrics();
  }

  List<StudySubjectMetric> get metrics => List.unmodifiable(_metrics);
  StudyPeriodFilter get periodFilter => _periodFilter;
  bool get isSyncing => _isSyncing;
  String? get lastSyncMessage => _lastSyncMessage;

  List<StudySubjectMetric> get filteredMetrics {
    final now = DateTime.now();
    switch (_periodFilter) {
      case StudyPeriodFilter.all:
        return _metrics;
      case StudyPeriodFilter.today:
        return _metrics
            .where((m) =>
                m.lastStudiedAt.year == now.year &&
                m.lastStudiedAt.month == now.month &&
                m.lastStudiedAt.day == now.day)
            .toList();
      case StudyPeriodFilter.week:
        final cutoff = now.subtract(const Duration(days: 7));
        return _metrics.where((m) => m.lastStudiedAt.isAfter(cutoff)).toList();
    }
  }

  int get totalMinutes =>
      filteredMetrics.fold(0, (sum, item) => sum + item.minutesStudied);

  int get totalGoalMinutes =>
      filteredMetrics.fold(0, (sum, item) => sum + item.dailyGoalMinutes);

  int get totalSessions =>
      filteredMetrics.fold(0, (sum, item) => sum + item.completedSessions);

  double get averageQuizScore {
    final list = filteredMetrics;
    if (list.isEmpty) return 0;
    final sum = list.fold(0, (acc, item) => acc + item.quizScorePercent);
    return sum / list.length;
  }

  void setPeriodFilter(StudyPeriodFilter filter) {
    if (_periodFilter == filter) return;
    _periodFilter = filter;
    notifyListeners();
  }

  void _loadLocalMetrics() {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) {
      _metrics = _defaultMetrics();
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        _metrics = _defaultMetrics();
        return;
      }
      final parsed = <StudySubjectMetric>[];
      for (final item in decoded) {
        if (item is Map) {
          parsed.add(
            StudySubjectMetric.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
      _metrics = parsed.isEmpty ? _defaultMetrics() : parsed;
    } catch (_) {
      _metrics = _defaultMetrics();
    }
  }

  Future<void> _saveLocalMetrics() async {
    final encoded = jsonEncode(_metrics.map((m) => m.toJson()).toList());
    await _prefs.setString(_storageKey, encoded);
  }

  Future<void> addStudyMinutes(String id, int addedMinutes) async {
    if (addedMinutes <= 0) return;
    final index = _metrics.indexWhere((m) => m.id == id);
    if (index == -1) return;

    final current = _metrics[index];
    _metrics[index] = current.copyWith(
      minutesStudied: current.minutesStudied + addedMinutes,
      completedSessions: current.completedSessions + 1,
      lastStudiedAt: DateTime.now(),
    );
    await _saveLocalMetrics();
    notifyListeners();
  }

  Future<void> updateDailyGoal(String id, int newGoalMinutes) async {
    if (newGoalMinutes <= 0) return;
    final index = _metrics.indexWhere((m) => m.id == id);
    if (index == -1) return;

    _metrics[index] = _metrics[index].copyWith(
      dailyGoalMinutes: newGoalMinutes,
    );
    await _saveLocalMetrics();
    notifyListeners();
  }

  Future<void> resetAllMetrics() async {
    _metrics = _defaultMetrics();
    _periodFilter = StudyPeriodFilter.all;
    await _saveLocalMetrics();
    notifyListeners();
  }

  Future<void> syncWithSupabase() async {
    final client = _supabase;
    if (client == null) {
      _lastSyncMessage = 'تم الحفظ محلياً (لم يتم ربط قاعدة البيانات)';
      notifyListeners();
      return;
    }

    _isSyncing = true;
    _lastSyncMessage = null;
    notifyListeners();

    try {
      final rows = _metrics.map((m) => m.toJson()).toList();
      await client.from('study_metrics').upsert(rows);
      _lastSyncMessage = 'تمت المزامنة بنجاح';
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Supabase sync error: $e');
      }
      _lastSyncMessage = 'تعذرت المزامنة، البيانات محفوظة محلياً';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  static List<StudySubjectMetric> _defaultMetrics() {
    final now = DateTime.now();
    return [
      StudySubjectMetric(
        id: 'math',
        subjectName: 'الرياضيات',
        category: 'القدرات والتحصيلي',
        minutesStudied: 75,
        dailyGoalMinutes: 90,
        completedSessions: 3,
        quizScorePercent: 88,
        lastStudiedAt: now,
      ),
      StudySubjectMetric(
        id: 'physics',
        subjectName: 'الفيزياء',
        category: 'التحصيلي',
        minutesStudied: 50,
        dailyGoalMinutes: 60,
        completedSessions: 2,
        quizScorePercent: 82,
        lastStudiedAt: now,
      ),
      StudySubjectMetric(
        id: 'chemistry',
        subjectName: 'الكيمياء',
        category: 'التحصيلي',
        minutesStudied: 45,
        dailyGoalMinutes: 60,
        completedSessions: 2,
        quizScorePercent: 85,
        lastStudiedAt: now.subtract(const Duration(days: 1)),
      ),
      StudySubjectMetric(
        id: 'biology',
        subjectName: 'الأحياء',
        category: 'التحصيلي',
        minutesStudied: 40,
        dailyGoalMinutes: 60,
        completedSessions: 1,
        quizScorePercent: 90,
        lastStudiedAt: now.subtract(const Duration(days: 2)),
      ),
    ];
  }
}
