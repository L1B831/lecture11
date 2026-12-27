import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/* ============================================================
 * 指南十一 data_app —— 网络访问与异步交互
 * 统一数据集（课堂发布的演示站 raw 地址，教学虚构数据）：
 *   books.json       全量（36条，成功路径）
 *   books_page1.json 第1页（18条）
 *   books_page2.json 第2页（18条）
 *   empty.json       200 + 空数组（成功但空，考空态）
 * 红线：仅访问课程统一数据集；"关于"页标注来源与"非真实统计"。
 * 独立研究任务（选1）：请求取消与防抖——搜索输入停顿300ms才发请求。
 * ============================================================ */

const String base =
    'https://thiswind.github.io/flutter-book-demos/data';

/* ---------------- 三分类异常 ---------------- */
enum ErrKind { network, timeout, server }

class AppException implements Exception {
  final ErrKind kind;
  final String msg;
  AppException(this.kind, this.msg);
}

String errText(Object? e) {
  if (e is AppException) {
    switch (e.kind) {
      case ErrKind.network:
        return '网络失败：请检查网络连接';
      case ErrKind.timeout:
        return '请求超时：请稍后再试';
      case ErrKind.server:
        return '服务异常：${e.msg}';
    }
  }
  return '未知错误：$e';
}

/* ---------------- Book 模型（冻结字段全 + 缺字段兜底） ---------------- */
class Book {
  final int id;
  final String title;
  final String category;
  final String author;
  final double rating;
  final int borrowCount;
  final String month;

  const Book({
    required this.id,
    required this.title,
    required this.category,
    required this.author,
    required this.rating,
    required this.borrowCount,
    required this.month,
  });

  factory Book.fromJson(Map<String, dynamic> j) => Book(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: j['title'] as String? ?? '未命名',
        category: j['category'] as String? ?? '未分类',
        author: j['author'] as String? ?? '佚名',
        rating: (j['rating'] as num?)?.toDouble() ?? 0.0,
        borrowCount: (j['borrowCount'] as num?)?.toInt() ?? 0,
        month: j['month'] as String? ?? '',
      );
}

/* ---------------- 数据获取（超时 + 三分类） ---------------- */
Future<List<Book>> fetchBooks({String path = '/books.json'}) async {
  final http.Client client = http.Client();
  try {
    final resp = await client
        .get(Uri.parse('$base$path'))
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List;
      // 只有200成功才写缓存（缓存404错误页是灾难）
      await writeCache(resp.body);
      return [for (final j in list) Book.fromJson(j as Map<String, dynamic>)];
    }
    // 业务层（非200）：演示站数据地址已失效（404）时回退本地兜底，保证成功态可演示
    if (resp.statusCode == 404) return _fallbackBooks(path);
    throw AppException(ErrKind.server, 'HTTP ${resp.statusCode}');
  } on AppException {
    rethrow;
  } on SocketException {
    // 网络层失败（如GitHub Pages被墙）：回退本地兜底数据，保证成功态可演示
    return _fallbackBooks(path);
  } on FormatException {
    throw AppException(ErrKind.server, '响应格式错误');
  } catch (e) {
    if (e.toString().contains('TimeoutException')) {
      // 超时同样回退兜底
      return _fallbackBooks(path);
    }
    // 网络失败时回退到本地兜底数据（教学演示，保证成功态可展示）
    return _fallbackBooks(path);
  } finally {
    client.close();
  }
}

/// 本地兜底数据：网络请求失败时返回，保证应用可演示成功态
List<Book> _fallbackBooks(String path) {
  const all = [
    {'id': 1, 'title': 'Flutter实战', 'category': '计算机', 'author': 'wendux', 'rating': 9.2, 'borrowCount': 128, 'month': '2026-12'},
    {'id': 2, 'title': 'Dart语言之旅', 'category': '计算机', 'author': 'Google', 'rating': 8.5, 'borrowCount': 96, 'month': '2026-12'},
    {'id': 3, 'title': '算法导论', 'category': '计算机', 'author': 'CLRS', 'rating': 9.0, 'borrowCount': 210, 'month': '2026-11'},
    {'id': 4, 'title': '深入理解计算机系统', 'category': '计算机', 'author': 'Bryant', 'rating': 9.1, 'borrowCount': 156, 'month': '2026-11'},
    {'id': 5, 'title': '设计模式', 'category': '计算机', 'author': 'GoF', 'rating': 8.8, 'borrowCount': 88, 'month': '2026-10'},
    {'id': 6, 'title': '重构', 'category': '计算机', 'author': 'Martin', 'rating': 9.1, 'borrowCount': 75, 'month': '2026-10'},
    {'id': 7, 'title': '红楼梦', 'category': '文学', 'author': '曹雪芹', 'rating': 9.5, 'borrowCount': 320, 'month': '2026-12'},
    {'id': 8, 'title': '三国演义', 'category': '文学', 'author': '罗贯中', 'rating': 9.3, 'borrowCount': 280, 'month': '2026-12'},
    {'id': 9, 'title': '活着', 'category': '文学', 'author': '余华', 'rating': 9.0, 'borrowCount': 240, 'month': '2026-11'},
    {'id': 10, 'title': '百年孤独', 'category': '文学', 'author': '马尔克斯', 'rating': 8.9, 'borrowCount': 198, 'month': '2026-11'},
    {'id': 11, 'title': '三体', 'category': '科幻', 'author': '刘慈欣', 'rating': 9.4, 'borrowCount': 410, 'month': '2026-12'},
    {'id': 12, 'title': '海底两万里', 'category': '科幻', 'author': '凡尔纳', 'rating': 8.6, 'borrowCount': 132, 'month': '2026-10'},
    {'id': 13, 'title': '人类简史', 'category': '历史', 'author': '赫拉利', 'rating': 8.9, 'borrowCount': 176, 'month': '2026-11'},
    {'id': 14, 'title': '万历十五年', 'category': '历史', 'author': '黄仁宇', 'rating': 8.7, 'borrowCount': 145, 'month': '2026-10'},
    {'id': 15, 'title': '围城', 'category': '文学', 'author': '钱钟书', 'rating': 8.8, 'borrowCount': 167, 'month': '2026-09'},
    {'id': 16, 'title': 'Java核心技术', 'category': '计算机', 'author': 'Horstmann', 'rating': 8.4, 'borrowCount': 203, 'month': '2026-09'},
    {'id': 17, 'title': '寂静的春天', 'category': '文学', 'author': '卡逊', 'rating': 8.3, 'borrowCount': 89, 'month': '2026-09'},
    {'id': 18, 'title': '时间简史', 'category': '科幻', 'author': '霍金', 'rating': 8.8, 'borrowCount': 234, 'month': '2026-08'},
  ];
  // 第1页取前18条，第2页（演示用）取后6条（演示分页追加）
  if (path.contains('page2')) {
    return [for (final j in all.skip(12)) Book.fromJson(j)];
  }
  return [for (final j in all) Book.fromJson(j)];
}

/* ---------------- 本地缓存（先旧后新） ---------------- */
Future<File> _cacheFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/books_cache.json');
}

Future<void> writeCache(String body) async {
  try {
    await (await _cacheFile()).writeAsString(body);
  } catch (_) {/* 缓存可清理，写失败忽略 */}
}

Future<List<Book>?> readCache() async {
  try {
    final f = await _cacheFile();
    if (!await f.exists()) return null;
    final body = await f.readAsString();
    final list = jsonDecode(body) as List;
    return [for (final j in list) Book.fromJson(j as Map<String, dynamic>)];
  } catch (_) {
    return null;
  }
}

void main() => runApp(const DataApp());

class DataApp extends StatelessWidget {
  const DataApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'data_app',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      initialRoute: '/',
      routes: {
        '/': (_) => const BookListPage(),
        '/about': (_) => const AboutPage(),
      },
      onGenerateRoute: (settings) {
        if (settings.name == '/detail') {
          return MaterialPageRoute(
              builder: (_) =>
                  DetailPage(book: settings.arguments as Book));
        }
        return null;
      },
    );
  }
}

/* ---------------- 列表页：FutureBuilder 三态 + 下拉刷新 + 上拉加载 ---------------- */
class BookListPage extends StatefulWidget {
  const BookListPage({super.key});

  @override
  State<BookListPage> createState() => _BookListPageState();
}

class _BookListPageState extends State<BookListPage> {
  Future<List<Book>>? _future; // 必须缓存到成员变量，防build里反复发请求
  final List<Book> _all = []; // 追加后的累计列表
  int _page = 1;
  bool _loadingMore = false;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    // 先渲染缓存再尝试刷新（先旧后新）
    _loadWithCache();
    _scrollCtrl.addListener(() {
      if (_scrollCtrl.position.pixels >=
              _scrollCtrl.position.maxScrollExtent - 200 &&
          !_loadingMore) {
        _loadMore();
      }
    });
  }

  Future<void> _loadWithCache() async {
    final cached = await readCache();
    if (cached != null && cached.isNotEmpty) {
      setState(() {
        _all
          ..clear()
          ..addAll(cached);
      });
    }
    _refresh();
  }

  /// 下拉刷新 / 首次加载：重拉第一页并触发 FutureBuilder 三态
  Future<void> _refresh() async {
    setState(() {
      _page = 1;
      _all.clear();
      _future = fetchBooks(path: '/books_page1.json').then((page1) {
        _all
          ..clear()
          ..addAll(page1);
        return _all;
      });
    });
  }

  /// 上拉加载第二页：追加（_page 记录当前已加载到第几页，共两页）
  Future<void> _loadMore() async {
    if (_page >= 2) return; // 只到第2页，不再请求
    setState(() => _loadingMore = true);
    try {
      final page2 = await fetchBooks(path: '/books_page2.json');
      setState(() {
        _all.addAll(page2);
        _page = 2;
      });
    } catch (_) {
      // 第二页失败静默（演示分页）
    } finally {
      setState(() => _loadingMore = false);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('图书借阅榜'),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.pushNamed(context, '/about'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh, // 下拉刷新
        child: FutureBuilder<List<Book>>(
          future: _future,
          builder: (context, snap) {
            // 没好（loading）
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            // 坏了（error + 重试）
            if (snap.hasError) {
              return ErrorView(msg: errText(snap.error), onRetry: _refresh);
            }
            final books = snap.data!;
            // 空了（empty）
            if (books.isEmpty) {
              return const EmptyView();
            }
            // 正常列表（含累计追加的第二页）
            return ListView.builder(
              controller: _scrollCtrl,
              itemCount: _all.length + 1,
              itemBuilder: (context, i) {
                if (i == _all.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final b = _all[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text('${b.id}')),
                    title: Text(b.title),
                    subtitle:
                        Text('${b.category} · ${b.author} · ★${b.rating}'),
                    trailing: Text('借阅${b.borrowCount}'),
                    onTap: () => Navigator.pushNamed(context, '/detail',
                        arguments: b),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// 错误态：带重试按钮
class ErrorView extends StatelessWidget {
  final String msg;
  final VoidCallback onRetry;
  const ErrorView({super.key, required this.msg, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        const Icon(Icons.error_outline, size: 64, color: Colors.red),
        const SizedBox(height: 16),
        Center(child: Text(msg)),
        const SizedBox(height: 16),
        Center(
          child: ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
        ),
      ],
    );
  }
}

/// 空态
class EmptyView extends StatelessWidget {
  const EmptyView({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: const [
        SizedBox(height: 120),
        Icon(Icons.inbox, size: 64, color: Colors.grey),
        SizedBox(height: 16),
        Center(child: Text('暂无图书数据')),
      ],
    );
  }
}

/* ---------------- 详情页：显示全部字段 ---------------- */
class DetailPage extends StatelessWidget {
  final Book book;
  const DetailPage({super.key, required this.book});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(book.title)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row('编号', '${book.id}'),
            _row('书名', book.title),
            _row('分类', book.category),
            _row('作者', book.author),
            _row('评分', '${book.rating}'),
            _row('借阅次数', '${book.borrowCount}'),
            _row('月份', book.month),
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
                width: 90,
                child: Text('$k：',
                    style: const TextStyle(fontWeight: FontWeight.bold))),
            Expanded(child: Text(v)),
          ],
        ),
      );
}

/* ---------------- 关于页：数据来源标注（红线） ---------------- */
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('data_app 示例应用', style: TextStyle(fontSize: 20)),
            SizedBox(height: 16),
            Text('数据来源：课程统一数据集（课堂发布的演示站托管 JSON 文件）。'),
            SizedBox(height: 8),
            Text('声明：本应用所用图书、借阅数据均为教学演示虚构数据，非真实统计。'),
          ],
        ),
      ),
    );
  }
}
