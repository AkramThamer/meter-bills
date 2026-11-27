import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class Db {
  static Database? _d;
  static const _t2 = 'CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, reading_id INTEGER, amount REAL, method TEXT, date TEXT)';
  static const _t3a = 'CREATE TABLE leases(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER, property TEXT, amount REAL)';
  static const _t3b = 'CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, category TEXT, amount REAL, note TEXT)';

  static Future<Database> get _db async {
    _d ??= await openDatabase(join(await getDatabasesPath(), 'meter.db'), version: 3,
        onCreate: (db, v) async {
      await db.execute('CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, cc TEXT)');
      await db.execute('CREATE TABLE readings(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER, type TEXT, prev REAL, curr REAL, rate REAL, fee REAL, total REAL, date TEXT, paid REAL DEFAULT 0, note TEXT)');
      await db.execute(_t2);
      await db.execute(_t3a);
      await db.execute(_t3b);
    }, onUpgrade: (db, o, n) async {
      if (o < 2) {
        await db.execute('ALTER TABLE readings ADD COLUMN paid REAL DEFAULT 0');
        await db.execute(_t2);
      }
      if (o < 3) {
        await db.execute('ALTER TABLE readings ADD COLUMN note TEXT');
        await db.execute(_t3a);
        await db.execute(_t3b);
      }
    });
    return _d!;
  }

  static Future<List<Map<String, dynamic>>> customers(String q) async =>
      (await _db).query('customers', where: 'name LIKE ? OR phone LIKE ?', whereArgs: ['%$q%', '%$q%'], orderBy: 'name');

  static Future<void> addCustomer(String name, String phone, String cc) async =>
      (await _db).insert('customers', {'name': name, 'phone': phone, 'cc': cc});

  static Future<void> updateCustomer(int id, String name, String phone, String cc) async =>
      (await _db).update('customers', {'name': name, 'phone': phone, 'cc': cc}, where: 'id=?', whereArgs: [id]);

  static Future<void> deleteCustomer(int id) async {
    final d = await _db;
    await d.rawDelete('DELETE FROM payments WHERE reading_id IN (SELECT id FROM readings WHERE customer_id=?)', [id]);
    await d.delete('readings', where: 'customer_id=?', whereArgs: [id]);
    await d.delete('leases', where: 'customer_id=?', whereArgs: [id]);
    await d.delete('customers', where: 'id=?', whereArgs: [id]);
  }

  static Future<Map<String, dynamic>?> last(int cid, String type) async {
    final r = await (await _db).query('readings',
        where: 'customer_id=? AND type=?', whereArgs: [cid, type], orderBy: 'id DESC', limit: 1);
    return r.isEmpty ? null : r.first;
  }

  static Future<void> addReading(Map<String, dynamic> m) async => (await _db).insert('readings', m);

  static Future<void> updateInvoice(int id, Map<String, Object?> m) async =>
      (await _db).update('readings', m, where: 'id=?', whereArgs: [id]);

  static Future<void> deleteInvoice(int id) async {
    final d = await _db;
    await d.delete('payments', where: 'reading_id=?', whereArgs: [id]);
    await d.delete('readings', where: 'id=?', whereArgs: [id]);
  }

  static Future<List<Map<String, dynamic>>> invoices({int? cid}) async => (await _db).rawQuery(
      'SELECT r.*, c.name, c.phone, c.cc FROM readings r JOIN customers c ON c.id=r.customer_id '
      '${cid != null ? 'WHERE r.customer_id=$cid ' : ''}ORDER BY r.id DESC');

  static Future<void> addPayment(int rid, double amount, String method, String date) async {
    final d = await _db;
    await d.insert('payments', {'reading_id': rid, 'amount': amount, 'method': method, 'date': date});
    await d.rawUpdate('UPDATE readings SET paid = paid + ? WHERE id=?', [amount, rid]);
  }

  static Future<List<Map<String, dynamic>>> payments(int rid) async =>
      (await _db).query('payments', where: 'reading_id=?', whereArgs: [rid], orderBy: 'id DESC');

  static Future<void> deletePayment(int id, int rid, double amount) async {
    final d = await _db;
    await d.delete('payments', where: 'id=?', whereArgs: [id]);
    await d.rawUpdate('UPDATE readings SET paid = MAX(paid - ?, 0) WHERE id=?', [amount, rid]);
  }

  static Future<List<Map<String, dynamic>>> leases() async => (await _db).rawQuery(
      'SELECT l.*, c.name FROM leases l JOIN customers c ON c.id=l.customer_id ORDER BY l.id DESC');

  static Future<void> addLease(int cid, String property, double amount) async =>
      (await _db).insert('leases', {'customer_id': cid, 'property': property, 'amount': amount});

  static Future<void> updateLease(int id, String property, double amount) async =>
      (await _db).update('leases', {'property': property, 'amount': amount}, where: 'id=?', whereArgs: [id]);

  static Future<void> deleteLease(int id) async => (await _db).delete('leases', where: 'id=?', whereArgs: [id]);

  /// ينشئ فاتورة إيجار لكل عقد لهذا الشهر (إن لم تكن موجودة) ويعيد عددها
  static Future<int> generateRent(String month, String date) async {
    final d = await _db;
    var n = 0;
    for (final l in await d.query('leases')) {
      final note = '${l['property']} - $month';
      final ex = await d.query('readings',
          where: 'customer_id=? AND type=? AND note=?', whereArgs: [l['customer_id'], 'إيجار', note]);
      if (ex.isEmpty) {
        await d.insert('readings', {
          'customer_id': l['customer_id'], 'type': 'إيجار', 'prev': 0.0, 'curr': 0.0, 'rate': 0.0,
          'fee': l['amount'], 'total': l['amount'], 'date': date, 'paid': 0.0, 'note': note,
        });
        n++;
      }
    }
    return n;
  }

  static Future<List<Map<String, dynamic>>> expenses() async =>
      (await _db).query('expenses', orderBy: 'date DESC, id DESC');

  static Future<void> addExpense(String date, String cat, double amount, String note) async =>
      (await _db).insert('expenses', {'date': date, 'category': cat, 'amount': amount, 'note': note});

  static Future<void> updateExpense(int id, String date, String cat, double amount, String note) async =>
      (await _db).update('expenses', {'date': date, 'category': cat, 'amount': amount, 'note': note},
          where: 'id=?', whereArgs: [id]);

  static Future<void> deleteExpense(int id) async => (await _db).delete('expenses', where: 'id=?', whereArgs: [id]);

  static Future<Map<String, num>> stats(String month) async {
    final d = await _db;
    Future<num> one(String sql, [List<Object?>? a]) async =>
        ((await d.rawQuery(sql, a)).first.values.first as num?) ?? 0;
    return {
      't': await one('SELECT COALESCE(SUM(total),0) FROM readings'),
      'p': await one('SELECT COALESCE(SUM(paid),0) FROM readings'),
      'n': await one('SELECT COUNT(*) FROM readings'),
      'u': await one('SELECT COALESCE(SUM(CASE WHEN paid < total-0.005 THEN 1 ELSE 0 END),0) FROM readings'),
      'c': await one('SELECT COUNT(*) FROM customers'),
      'exp': await one('SELECT COALESCE(SUM(amount),0) FROM expenses'),
      'mc': await one('SELECT COALESCE(SUM(amount),0) FROM payments WHERE substr(date,1,7)=?', [month]),
      'me': await one('SELECT COALESCE(SUM(amount),0) FROM expenses WHERE substr(date,1,7)=?', [month]),
    };
  }
}
