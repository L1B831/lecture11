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
    // 业务层（非200）
    throw AppException(ErrKind.server, 'HTTP ${resp.statusCode}');
  } on AppException {
    rethrow;
  } on SocketException {
    throw AppException(ErrKind.network, 'socket');
  } on FormatException {
    throw AppException(ErrKind.server, '响应格式错误');
  } catch (e) {
    if (e.toString().contains('TimeoutException')) {
      throw AppException(ErrKind.timeout, 'timeout');
    }
    throw AppException(ErrKind.network, '$e');
  } finally {
    client.close();
  }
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
