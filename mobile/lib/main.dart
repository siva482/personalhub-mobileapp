import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// - Android Emulator: 'http://10.0.2.2:8000'
// - Real Android Phone (same Wi-Fi): 'http://<YOUR_LAPTOP_IPV4>:8000'
const String apiBaseUrl = 'http://10.0.2.2:8000';

void main() {
  runApp(const PersonalHubApp());
}

class PersonalHubApp extends StatelessWidget {
  const PersonalHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Personal Hub',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  bool _loading = false;

  double _totalExpenses = 0;
  double _totalIouPending = 0;
  List<dynamic> _transactions = [];
  List<dynamic> _notes = [];
  List<dynamic> _reminders = [];
  List<dynamic> _roadmap = [];
  List<dynamic> _news = [];

  @override
  void initState() {
    super.initState();
    _refreshAll();
  }

  Future<void> _refreshAll() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/transactions')),
        http.get(Uri.parse('$apiBaseUrl/notes')),
        http.get(Uri.parse('$apiBaseUrl/reminders')),
        http.get(Uri.parse('$apiBaseUrl/roadmap')),
        http.get(Uri.parse('$apiBaseUrl/cyber-news')),
      ]);

      if (!mounted) return;
      final txData = jsonDecode(results[0].body);
      final noteData = jsonDecode(results[1].body);
      final remData = jsonDecode(results[2].body);
      final roadData = jsonDecode(results[3].body);
      final newsData = jsonDecode(results[4].body);

      setState(() {
        _totalExpenses = (txData['total_expenses'] as num).toDouble();
        _totalIouPending = (txData['total_iou_pending'] as num).toDouble();
        _transactions = txData['items'];
        _notes = noteData['items'];
        _reminders = remData['items'];
        _roadmap = roadData['items'];
        _news = newsData['items'];
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backend error ($apiBaseUrl): $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _settleIou(int id) async {
    await http.patch(Uri.parse('$apiBaseUrl/transactions/$id/settle'));
    await _refreshAll();
  }

  Future<void> _toggleReminder(int id) async {
    await http.patch(Uri.parse('$apiBaseUrl/reminders/$id/toggle'));
    await _refreshAll();
  }

  Future<void> _cycleRoadmapStatus(int id, String currentStatus) async {
    const order = ['To Learn', 'Learning', 'Mastered'];
    final next = order[(order.indexOf(currentStatus) + 1) % order.length];
    await http.patch(
      Uri.parse('$apiBaseUrl/roadmap/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'status': next}),
    );
    await _refreshAll();
  }

  Future<void> _saveArticleToLearnings(String title, String link) async {
    await http.post(
      Uri.parse('$apiBaseUrl/notes'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'kind': 'learning', 'title': title, 'content': link}),
    );
    await _refreshAll();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved to My Learnings!')),
      );
    }
  }

  void _openQuickCapture() {
    final titleCtrl = TextEditingController();
    final extraCtrl = TextEditingController();
    String selected = 'expense';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Instant Capture',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('Expense')),
                    ButtonSegment(value: 'iou', label: Text('Money Given')),
                    ButtonSegment(value: 'idea', label: Text('Idea')),
                    ButtonSegment(value: 'learning', label: Text('Learning')),
                    ButtonSegment(value: 'reminder', label: Text('Reminder')),
                  ],
                  selected: {selected},
                  onSelectionChanged: (v) =>
                      setModalState(() => selected = v.first),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: selected == 'iou'
                      ? 'Person & reason (e.g. Rahul - Lunch)'
                      : 'Title',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: extraCtrl,
                keyboardType: (selected == 'expense' || selected == 'iou')
                    ? TextInputType.number
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: (selected == 'expense' || selected == 'iou')
                      ? 'Amount (₹)'
                      : (selected == 'reminder'
                          ? 'When? (e.g. Tomorrow 6 PM)'
                          : 'Notes (optional)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final title = titleCtrl.text.trim();
                    final extra = extraCtrl.text.trim();
                    if (title.isEmpty) return;

                    if (selected == 'expense' || selected == 'iou') {
                      await http.post(
                        Uri.parse('$apiBaseUrl/transactions'),
                        headers: {'Content-Type': 'application/json'},
                        body: jsonEncode({
                          'kind': selected,
                          'title': title,
                          'amount': double.tryParse(extra) ?? 0,
                        }),
                      );
                    } else if (selected == 'reminder') {
                      await http.post(
                        Uri.parse('$apiBaseUrl/reminders'),
                        headers: {'Content-Type': 'application/json'},
                        body: jsonEncode({
                          'title': title,
                          'due_date': extra.isEmpty ? 'Today' : extra,
                        }),
                      );
                    } else {
                      await http.post(
                        Uri.parse('$apiBaseUrl/notes'),
                        headers: {'Content-Type': 'application/json'},
                        body: jsonEncode({
                          'kind': selected,
                          'title': title,
                          'content': extra,
                        }),
                      );
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refreshAll();
                  },
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_buildMoneyTab(), _buildMindTab(), _buildCyberTab()];
    final titles = ['Money & IOUs', 'Mind & Reminders', 'Cyber & AI Hub'];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshAll),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : pages[_tabIndex],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openQuickCapture,
        icon: const Icon(Icons.add),
        label: const Text('Capture'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Money',
          ),
          NavigationDestination(
            icon: Icon(Icons.lightbulb_outline),
            label: 'Mind',
          ),
          NavigationDestination(
            icon: Icon(Icons.security_outlined),
            label: 'Cyber & AI',
          ),
        ],
      ),
    );
  }

  Widget _buildMoneyTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        const Text('Total Expenses'),
                        Text(
                          '₹${_totalExpenses.toStringAsFixed(0)}',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        const Text('Pending IOUs'),
                        Text(
                          '₹${_totalIouPending.toStringAsFixed(0)}',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _transactions.isEmpty
              ? const Center(child: Text('No entries yet. Tap "+ Capture".'))
              : ListView.builder(
                  itemCount: _transactions.length,
                  itemBuilder: (_, idx) {
                    final item = _transactions[idx];
                    final isIou = item['kind'] == 'iou';
                    final settled = item['is_settled'] == 1;
                    return ListTile(
                      leading: Icon(isIou
                          ? Icons.person_outline
                          : Icons.receipt_long),
                      title: Text(item['title']),
                      subtitle: Text(isIou
                          ? (settled ? 'IOU • Settled' : 'IOU • Pending')
                          : 'Expense'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '₹${item['amount']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          if (isIou && !settled)
                            IconButton(
                              tooltip: 'Mark Settled',
                              icon: const Icon(Icons.check_circle_outline),
                              onPressed: () => _settleIou(item['id']),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMindTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Reminders',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        if (_reminders.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('No reminders yet.'),
          ),
        ..._reminders.map((r) {
          final done = r['is_done'] == 1;
          return CheckboxListTile(
            value: done,
            onChanged: (_) => _toggleReminder(r['id']),
            title: Text(
              r['title'],
              style: TextStyle(
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: Text('Due: ${r['due_date']}'),
          );
        }),
        const Divider(height: 24),
        const Text('Ideas & My Learnings',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        if (_notes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('No ideas or learnings yet. Tap "+ Capture".'),
          ),
        ..._notes.map(
          (n) => ListTile(
            leading: Icon(
              n['kind'] == 'learning' ? Icons.menu_book : Icons.bolt,
            ),
            title: Text(n['title']),
            subtitle: Text(
              '${n['kind'].toString().toUpperCase()} • ${n['content'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCyberTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('AI & Cybersecurity Upskilling (Tap to update)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        ..._roadmap.map((r) {
          final status = r['status'] as String;
          return Card(
            child: ListTile(
              title: Text(r['topic']),
              subtitle: Text(r['track']),
              trailing: Chip(label: Text(status)),
              onTap: () => _cycleRoadmapStatus(r['id'], status),
            ),
          );
        }),
        const Divider(height: 28),
        const Text('Latest Cybersecurity Updates',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (_news.isEmpty)
          const Text('No headlines loaded (check internet or tap refresh).'),
        ..._news.map(
          (a) => Card(
            child: ListTile(
              title: Text(a['title']),
              subtitle: Text(a['source']),
              trailing: IconButton(
                tooltip: 'Save to Learnings',
                icon: const Icon(Icons.bookmark_add_outlined),
                onPressed: () =>
                    _saveArticleToLearnings(a['title'], a['link']),
              ),
            ),
          ),
        ),
      ],
    );
  }
}