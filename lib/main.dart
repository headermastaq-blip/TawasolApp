import 'lib/firebase_options.dart';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

const kPrimary = Color(0xFF7C4DFF);
final _db = FirebaseFirestore.instance;
final _auth = FirebaseAuth.instance;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'دردشة',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: kPrimary),
          useMaterial3: true,
          appBarTheme: const AppBarTheme(
              backgroundColor: kPrimary, foregroundColor: Colors.white),
          floatingActionButtonTheme: const FloatingActionButtonThemeData(
              backgroundColor: kPrimary, foregroundColor: Colors.white),
        ),
        home: StreamBuilder<User?>(
          stream: _auth.authStateChanges(),
          builder: (_, s) => s.data == null ? const LoginPage() : const HomePage(),
        ),
      );
}

// ---------------- تسجيل الدخول ----------------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _verificationId;
  bool _loading = false;

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _sendCode() async {
    if (_name.text.trim().isEmpty || _phone.text.trim().isEmpty) {
      return _msg('أدخل الاسم ورقم الهاتف مع رمز الدولة، مثال: +9647xxxxxxxxx');
    }
    setState(() => _loading = true);
    await _auth.verifyPhoneNumber(
      phoneNumber: _phone.text.trim(),
      verificationCompleted: (c) async {
        await _auth.signInWithCredential(c);
        await _saveUser();
      },
      verificationFailed: (e) {
        setState(() => _loading = false);
        _msg(e.message ?? 'فشل التحقق');
      },
      codeSent: (id, _) => setState(() {
        _verificationId = id;
        _loading = false;
      }),
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> _verify() async {
    setState(() => _loading = true);
    try {
      final cred = PhoneAuthProvider.credential(
          verificationId: _verificationId!, smsCode: _code.text.trim());
      await _auth.signInWithCredential(cred);
      await _saveUser();
    } catch (_) {
      _msg('الرمز غير صحيح');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveUser() async {
    final u = _auth.currentUser!;
    await _db.collection('users').doc(u.uid).set({
      'name': _name.text.trim().isEmpty ? u.phoneNumber : _name.text.trim(),
      'phone': u.phoneNumber,
    }, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const CircleAvatar(
                  radius: 44,
                  backgroundColor: kPrimary,
                  child: Icon(Icons.send, size: 40, color: Colors.white)),
              const SizedBox(height: 24),
              if (_verificationId == null) ...[
                TextField(
                    controller: _name,
                    decoration: const InputDecoration(
                        labelText: 'الاسم', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                        labelText: 'رقم الهاتف (+964...)',
                        border: OutlineInputBorder())),
              ] else
                TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'رمز التحقق', border: OutlineInputBorder())),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: kPrimary),
                  onPressed: _loading
                      ? null
                      : (_verificationId == null ? _sendCode : _verify),
                  child: Text(_loading
                      ? '...'
                      : (_verificationId == null ? 'إرسال الرمز' : 'تأكيد')),
                ),
              ),
            ]),
          ),
        ),
      );
}

// ---------------- قائمة المحادثات ----------------
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  Future<void> _newChat(BuildContext context) async {
    final ctrl = TextEditingController();
    final phone = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('محادثة جديدة'),
        content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(hintText: '+964...')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, ctrl.text.trim()),
              child: const Text('بدء')),
        ],
      ),
    );
    if (phone == null || phone.isEmpty) return;
    final q = await _db.collection('users').where('phone', isEqualTo: phone).get();
    if (!context.mounted) return;
    if (q.docs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('المستخدم غير موجود')));
      return;
    }
    final other = q.docs.first;
    final me = _auth.currentUser!;
    final ids = [me.uid, other.id]..sort();
    final chatId = ids.join('_');
    final myDoc = await _db.collection('users').doc(me.uid).get();
    await _db.collection('chats').doc(chatId).set({
      'participants': ids,
      'names': {me.uid: myDoc['name'], other.id: other['name']},
    }, SetOptions(merge: true));
    if (!context.mounted) return;
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => ChatPage(chatId: chatId, title: other['name'])));
  }

  @override
  Widget build(BuildContext context) {
    final uid = _auth.currentUser!.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('الدردشات'), actions: [
        IconButton(icon: const Icon(Icons.logout), onPressed: _auth.signOut),
      ]),
      floatingActionButton: FloatingActionButton(
          onPressed: () => _newChat(context), child: const Icon(Icons.edit)),
      body: StreamBuilder<QuerySnapshot>(
        stream: _db.collection('chats').where('participants', arrayContains: uid).snapshots(),
        builder: (_, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final docs = s.data!.docs.toList()
            ..sort((a, b) {
              final ta = (a.data() as Map)['updatedAt'] as Timestamp?;
              final tb = (b.data() as Map)['updatedAt'] as Timestamp?;
              return (tb?.millisecondsSinceEpoch ?? 0)
                  .compareTo(ta?.millisecondsSinceEpoch ?? 0);
            });
          if (docs.isEmpty) return const Center(child: Text('لا توجد محادثات بعد'));
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final d = docs[i].data() as Map<String, dynamic>;
              final otherId = (d['participants'] as List).firstWhere((p) => p != uid);
              final name = (d['names'] as Map)[otherId] ?? '';
              return ListTile(
                leading: CircleAvatar(
                    backgroundColor: kPrimary,
                    child: Text(name.isEmpty ? '?' : name[0],
                        style: const TextStyle(color: Colors.white))),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(d['lastMessage'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ChatPage(chatId: docs[i].id, title: name))),
              );
            },
          );
        },
      ),
    );
  }
}

// ---------------- شاشة الدردشة ----------------
class ChatPage extends StatefulWidget {
  final String chatId, title;
  const ChatPage({super.key, required this.chatId, required this.title});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _text = TextEditingController();
  final _uid = _auth.currentUser!.uid;

  CollectionReference get _msgs =>
      _db.collection('chats').doc(widget.chatId).collection('messages');

  Future<void> _send({String? text, String? imageUrl}) async {
    await _msgs.add({
      'sender': _uid,
      'text': text,
      'image': imageUrl,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _db.collection('chats').doc(widget.chatId).update({
      'lastMessage': imageUrl != null ? '📷 صورة' : text,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _sendImage() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (f == null) return;
    final ref = FirebaseStorage.instance
        .ref('chat_images/${widget.chatId}/${DateTime.now().millisecondsSinceEpoch}.jpg');
    await ref.putFile(File(f.path));
    await _send(imageUrl: await ref.getDownloadURL());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _msgs.orderBy('createdAt', descending: true).snapshots(),
              builder: (_, s) {
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final docs = s.data!.docs;
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: docs.length,
                  itemBuilder: (_, i) {
                    final m = docs[i].data() as Map<String, dynamic>;
                    final mine = m['sender'] == _uid;
                    return Align(
                      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.all(10),
                        constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75),
                        decoration: BoxDecoration(
                          color: mine ? kPrimary : Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: m['image'] != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(m['image']))
                            : Text(m['text'] ?? '',
                                style: TextStyle(
                                    color: mine ? Colors.white : Colors.black87)),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                IconButton(icon: const Icon(Icons.attach_file), onPressed: _sendImage),
                Expanded(
                  child: TextField(
                    controller: _text,
                    decoration: InputDecoration(
                        hintText: 'اكتب رسالة...',
                        filled: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none)),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send, color: kPrimary),
                  onPressed: () {
                    final t = _text.text.trim();
                    if (t.isEmpty) return;
                    _text.clear();
                    _send(text: t);
                  },
                ),
              ]),
            ),
          ),
        ]),
      );
}
