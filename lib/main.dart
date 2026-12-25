import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GramBondhu());
}

class GramBondhu extends StatelessWidget {
  const GramBondhu({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'GramBondhu',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const ChatHome(),
    );
  }
}

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});

  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  final Nearby nearby = Nearby();
  final Map<String, String> peers = {};
  final Set<String> connected = {};
  final Map<String, List<Map<String, dynamic>>> chats = {};

  SharedPreferences? prefs;
  String myName = '';
  String myId = '';
  String status = 'অফলাইন';
  bool searching = false;

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    prefs = await SharedPreferences.getInstance();
    myName = prefs!.getString('myName') ?? '';
    myId = prefs!.getString('myId') ??
        DateTime.now().millisecondsSinceEpoch.toString();

    final saved = prefs!.getString('chats');
    if (saved != null) {
      final decoded = jsonDecode(saved) as Map<String, dynamic>;
      decoded.forEach((key, value) {
        chats[key] = List<Map<String, dynamic>>.from(
          (value as List).map((e) => Map<String, dynamic>.from(e)),
        );
      });
    }

    await prefs!.setString('myId', myId);

    if (myName.isEmpty && mounted) {
      await editName();
    }
    if (mounted) setState(() {});
  }

  Future<void> saveData() async {
    await prefs?.setString('chats', jsonEncode(chats));
  }

  Future<void> editName() async {
    final c = TextEditingController(text: myName);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('আপনার নাম লিখুন'),
        content: TextField(
          controller: c,
          decoration: const InputDecoration(hintText: 'নাম'),
        ),
        actions: [
          ElevatedButton(
            onPressed: () async {
              if (c.text.trim().isEmpty) return;
              myName = c.text.trim();
              await prefs?.setString('myName', myName);
              if (mounted) setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          )
        ],
      ),
    );
  }

  Future<bool> askPermissions() async {
    final permissions = <Permission>[
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.nearbyWifiDevices,
    ];

    bool allowed = true;
    for (final permission in permissions) {
      final result = await permission.request();
      if (!result.isGranted && !result.isLimited) {
        allowed = false;
      }
    }
    return allowed;
  }

  void receiveMessage(String endpointId, Payload payload) async {
    if (payload.type != PayloadType.BYTES || payload.bytes == null) return;

    try {
      final data = jsonDecode(utf8.decode(payload.bytes!));
      final peerName = peers[endpointId] ?? 'অজানা ব্যবহারকারী';
      final key = data['senderId']?.toString() ?? endpointId;

      chats.putIfAbsent(key, () => []);
      chats[key]!.add({
        'text': data['text'] ?? '',
        'time': data['time'] ?? DateTime.now().toIso8601String(),
        'mine': false,
        'name': peerName,
      });

      await saveData();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> acceptPeer(String id) async {
    await nearby.acceptConnection(
      id,
      onPayLoadRecieved: receiveMessage,
    );
  }

  Future<void> startAdvertising() async {
    if (!await askPermissions()) {
      showMessage('প্রয়োজনীয় Permission দিন');
      return;
    }

    try {
      final result = await nearby.startAdvertising(
        myName,
        Strategy.P2P_CLUSTER,
        onConnectionInitiated: (id, info) async {
          peers[id] = info.endpointName;
          await acceptPeer(id);
        },
        onConnectionResult: (id, result) {
          if (result.toString().contains('SUCCESS')) {
            connected.add(id);
            peers[id] ??= 'Connected user';
            status = 'সংযুক্ত';
          } else {
            status = 'সংযোগ ব্যর্থ';
          }
          if (mounted) setState(() {});
        },
        onDisconnected: (id) {
          connected.remove(id);
          status = 'সংযোগ বিচ্ছিন্ন';
          if (mounted) setState(() {});
        },
        serviceId: 'com.grambondhu.app',
      );

      status = result ? 'আপনার ফোন দৃশ্যমান' : 'চালু হয়নি';
      if (mounted) setState(() {});
    } catch (e) {
      showMessage('Advertising Error: $e');
    }
  }

  Future<void> startDiscovery() async {
    if (!await askPermissions()) {
      showMessage('প্রয়োজনীয় Permission দিন');
      return;
    }

    peers.clear();
    searching = true;
    status = 'ফোন খোঁজা হচ্ছে...';
    setState(() {});

    try {
      await nearby.startDiscovery(
        myName,
        Strategy.P2P_CLUSTER,
        onEndpointFound: (id, name, serviceId) {
          if (serviceId == 'com.grambondhu.app') {
            peers[id] = name;
            if (mounted) setState(() {});
          }
        },
        onEndpointLost: (id) {
          peers.remove(id);
          if (mounted) setState(() {});
        },
        serviceId: 'com.grambondhu.app',
      );
    } catch (e) {
      showMessage('Search Error: $e');
    }
  }

  Future<void> connectPeer(String id) async {
    try {
      await nearby.requestConnection(
        myName,
        id,
        onConnectionInitiated: (endpointId, info) async {
          peers[endpointId] = info.endpointName;
          await acceptPeer(endpointId);
        },
        onConnectionResult: (endpointId, result) {
          if (result.toString().contains('SUCCESS')) {
            connected.add(endpointId);
            status = 'সংযুক্ত';
            showMessage('ফোন সংযুক্ত হয়েছে');
          } else {
            status = 'সংযোগ ব্যর্থ';
            showMessage('সংযোগ হয়নি');
          }
          if (mounted) setState(() {});
        },
        onDisconnected: (endpointId) {
          connected.remove(endpointId);
          if (mounted) setState(() {});
        },
      );
    } catch (e) {
      showMessage('Connect Error: $e');
    }
  }

  Future<void> sendMessage(
    String endpointId,
    String peerKey,
    String text,
  ) async {
    if (!connected.contains(endpointId)) {
      showMessage('আগে ফোন Connect করুন');
      return;
    }

    final now = DateTime.now().toIso8601String();
    final data = {
      'senderId': myId,
      'text': text,
      'time': now,
    };

    try {
      await nearby.sendBytesPayload(
        endpointId,
        Uint8List.fromList(utf8.encode(jsonEncode(data))),
      );

      chats.putIfAbsent(peerKey, () => []);
      chats[peerKey]!.add({
        'text': text,
        'time': now,
        'mine': true,
        'name': myName,
      });

      await saveData();
      if (mounted) setState(() {});
    } catch (e) {
      showMessage('Message পাঠানো যায়নি: $e');
    }
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    nearby.stopDiscovery();
    nearby.stopAdvertising();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
        title: const Text('গ্রামবন্ধু'),
        actions: [
          IconButton(
            onPressed: editName,
            icon: const Icon(Icons.person),
          ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(
              child: Icon(Icons.wifi_tethering),
            ),
            title: Text(myName.isEmpty ? 'ব্যবহারকারী' : myName),
            subtitle: Text('ID: $myId\n$status'),
            isThreeLine: true,
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: startAdvertising,
                  icon: const Icon(Icons.visibility),
                  label: const Text('দৃশ্যমান করুন'),
                ),
                ElevatedButton.icon(
                  onPressed: startDiscovery,
                  icon: const Icon(Icons.search),
                  label: const Text('ফোন খুঁজুন'),
                ),
              ],
            ),
          ),
          const Divider(),
          if (peers.isNotEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('কাছের ব্যবহারকারী'),
            ),
          ...peers.entries.map(
            (entry) => ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.person),
              ),
              title: Text(entry.value),
              subtitle: Text(
                connected.contains(entry.key) ? 'Connected' : 'কানেক্ট করুন',
              ),
              trailing: connected.contains(entry.key)
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : ElevatedButton(
                      onPressed: () => connectPeer(entry.key),
                      child: const Text('Connect'),
                    ),
              onTap: connected.contains(entry.key)
                  ? () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatPage(
                            name: entry.value,
                            peerKey: entry.key,
                            send: (text) => sendMessage(
                              entry.key,
                              entry.key,
                              text,
                            ),
                            messages: chats[entry.key] ?? [],
                          ),
                        ),
                      ).then((_) => setState(() {}));
                    }
                  : null,
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'আপনার Chat List',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: chats.entries.map((entry) {
                final list = entry.value;
                final last = list.isEmpty ? '' : list.last['text'].toString();
                final name = list.isEmpty
                    ? 'Saved Chat'
                    : list.last['name'].toString();

                return ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person),
                  ),
                  title: Text(name),
                  subtitle: Text(last),
                  onTap: () {
                    final endpoint = peers.keys.cast<String?>().firstWhere(
                      (id) => id == entry.key,
                      orElse: () => null,
                    );

                    if (endpoint == null || !connected.contains(endpoint)) {
                      showMessage('এই Chat-এ মেসেজ পাঠাতে ফোনটি Connect করুন');
                      return;
                    }

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatPage(
                          name: name,
                          peerKey: entry.key,
                          send: (text) => sendMessage(
                            endpoint,
                            entry.key,
                            text,
                          ),
                          messages: chats[entry.key] ?? [],
                        ),
                      ),
                    ).then((_) => setState(() {}));
                  },
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  final String name;
  final String peerKey;
  final List<Map<String, dynamic>> messages;
  final Future<void> Function(String) send;

  const ChatPage({
    super.key,
    required this.name,
    required this.peerKey,
    required this.messages,
    required this.send,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    controller.clear();
    await widget.send(text);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
        title: Text(widget.name),
        actions: [
          IconButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Audio Call এখনো প্রস্তুত নয়')),
            ),
            icon: const Icon(Icons.call),
          ),
          IconButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Video Call এখনো প্রস্তুত নয়')),
            ),
            icon: const Icon(Icons.videocam),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount: widget.messages.length,
              itemBuilder: (context, index) {
                final msg = widget.messages[
                    widget.messages.length - 1 - index];
                final mine = msg['mine'] == true;

                return Align(
                  alignment:
                      mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(maxWidth: 280),
                    decoration: BoxDecoration(
                      color: mine ? Colors.green.shade100 : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(msg['text'].toString()),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        hintText: 'মেসেজ লিখুন...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(25)),
                        ),
                      ),
                      onSubmitted: (_) => submit(),
                    ),
                  ),
                  IconButton(
                    onPressed: submit,
                    icon: const Icon(Icons.send, color: Colors.green),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
