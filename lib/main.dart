import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'analytics_cards_and_dialogs.dart';
import 'analytics_models_and_stores.dart';

const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: '');
const String _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SupabaseClient? supabaseClient;
  if (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(
      url: _supabaseUrl,
      anonKey: _supabaseAnonKey,
    );
    supabaseClient = Supabase.instance.client;
  }

  final prefs = await SharedPreferences.getInstance();
  final store = StudyAnalyticsStore(
    prefs: prefs,
    supabase: supabaseClient,
  );

  runApp(StudyAnalyticsApp(store: store));
}

class StudyAnalyticsApp extends StatelessWidget {
  final StudyAnalyticsStore store;

  const StudyAnalyticsApp({
    super.key,
    required this.store,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'لوحة تحليلات المذاكرة',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
      ),
      home: StudyDashboardScreen(store: store),
    );
  }
}

class StudyDashboardScreen extends StatelessWidget {
  final StudyAnalyticsStore store;

  const StudyDashboardScreen({
    super.key,
    required this.store,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final metrics = store.filteredMetrics;
          final avgQuiz = store.averageQuizScore.round();

          return Scaffold(
            appBar: AppBar(
              title: const Text('لوحة تحليلات المذاكرة'),
              actions: [
                IconButton(
                  tooltip: 'مزامنة مع Supabase',
                  onPressed: store.isSyncing
                      ? null
                      : () async {
                          await store.syncWithSupabase();
                          if (!context.mounted || store.lastSyncMessage == null) {
                            return;
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(store.lastSyncMessage!)),
                          );
                        },
                  icon: store.isSyncing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync_outlined),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'reset') {
                      await store.resetAllMetrics();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تمت إعادة تعيين البيانات الافتراضية')),
                      );
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'reset',
                      child: Text('إعادة تعيين البيانات'),
                    ),
                  ],
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<StudyPeriodFilter>(
                    segments: const [
                      ButtonSegment(
                        value: StudyPeriodFilter.all,
                        label: Text('الكل'),
                        icon: Icon(Icons.layers_outlined),
                      ),
                      ButtonSegment(
                        value: StudyPeriodFilter.today,
                        label: Text('اليوم'),
                        icon: Icon(Icons.today_outlined),
                      ),
                      ButtonSegment(
                        value: StudyPeriodFilter.week,
                        label: Text('آخر 7 أيام'),
                        icon: Icon(Icons.date_range_outlined),
                      ),
                    ],
                    selected: {store.periodFilter},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) {
                        store.setPeriodFilter(selection.first);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SummaryStatCard(
                        title: 'إجمالي المذاكرة',
                        value: '${store.totalMinutes} د',
                        subtitle: 'من أصل ${store.totalGoalMinutes} د هدف',
                        icon: Icons.timer_outlined,
                        accentColor: Colors.indigo,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SummaryStatCard(
                        title: 'الجلسات والاختبارات',
                        value: '${store.totalSessions} جلسة',
                        subtitle: 'متوسط الاختبارات $avgQuiz%',
                        icon: Icons.insights_outlined,
                        accentColor: Colors.teal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'أداء المواد الدراسية',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 10),
                if (metrics.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('لا توجد مواد مسجلة ضمن هذا الفلتر حالياً.'),
                      ),
                    ),
                  )
                else
                  ...metrics.map(
                    (metric) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SubjectMetricCard(
                        metric: metric,
                        onAddSession: () => store.addStudyMinutes(metric.id, 15),
                        onEditGoal: () async {
                          final newGoal = await showEditGoalDialog(
                            context,
                            metric: metric,
                          );
                          if (newGoal != null) {
                            await store.updateDailyGoal(metric.id, newGoal);
                          }
                        },
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
