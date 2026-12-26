import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';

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
  final Map<String, String> peerIds = {};
  final Set<String> connected = {};
  final Set<String> connecting = {};
  final Map<String, int> connectionAttempts = {};
  final Set<int> activeConnectionAttempts = {};
  int connectionAttemptCounter = 0;
  final Map<String, List<Map<String, dynamic>>> chats = {};
  final Map<String, String> groupNames = {};
  final Map<String, Set<String>> groupMembers = {};

  SharedPreferences? prefs;
  String myName = '';
  String myId = '';
  String status = 'অফলাইন';
  bool searching = false;
  bool advertising = false;
  bool discovering = false;
  bool startingNearby = false;
  final ValueNotifier<int> chatUpdates = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    prefs = await SharedPreferences.getInstance();

    myName = prefs!.getString('myName') ?? '';
    myId =
        prefs!.getString('myId') ??
        DateTime.now().millisecondsSinceEpoch.toString();

    final saved = prefs!.getString('chats');
    if (saved != null) {
      try {
        final decoded = jsonDecode(saved);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is! List) continue;
            final messages = <Map<String, dynamic>>[];
            for (final item in entry.value as List) {
              if (item is Map) {
                messages.add(Map<String, dynamic>.from(item));
              }
            }
            chats[entry.key.toString()] = messages;
          }
        }
      } catch (e) {
        debugPrint('Chat history load error: $e');
      }
    }

    final savedGroups = prefs!.getString('groupNames');
    if (savedGroups != null) {
      try {
        final decoded = jsonDecode(savedGroups);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            groupNames[key.toString()] = value.toString();
          });
        }
      } catch (e) {
        debugPrint('Group names load error: $e');
      }
    }

    final savedMembers = prefs!.getString('groupMembers');
    if (savedMembers != null) {
      try {
        final decoded = jsonDecode(savedMembers);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (value is List) {
              groupMembers[key.toString()] = value
                  .map((e) => e.toString())
                  .toSet();
            }
          });
        }
      } catch (e) {
        debugPrint('Group members load error: $e');
      }
    }

    await prefs!.setString('myId', myId);

    if (myName.isEmpty && mounted) {
      await editName();
    }
    if (mounted) setState(() {});
  }

  Future<void> saveData() async {
    await prefs?.setString('chats', jsonEncode(chats));
    await prefs?.setString('groupNames', jsonEncode(groupNames));
    await prefs?.setString(
      'groupMembers',
      jsonEncode(
        groupMembers.map((key, value) => MapEntry(key, value.toList())),
      ),
    );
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
          ),
        ],
      ),
    );
  }

  Future<bool> askPermissions() async {
    final android = await DeviceInfoPlugin().androidInfo;
    final sdk = android.version.sdkInt;

    final requiredPermissions = <Permission>[];

    if (sdk <= 32) {
      requiredPermissions.add(Permission.location);
    }

    if (sdk >= 31) {
      requiredPermissions.addAll([
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ]);
    }

    if (sdk >= 33) {
      requiredPermissions.add(Permission.nearbyWifiDevices);
    }

    for (final permission in requiredPermissions) {
      final result = await permission.request();
      if (!result.isGranted) {
        showMessage('Permission দিন: $permission');
        return false;
      }
    }

    if (sdk <= 32) {
      final locationOn = await Permission.location.serviceStatus.isEnabled;
      if (!locationOn) {
        showMessage('ফোনের Location/GPS চালু করুন');
        return false;
      }
    }

    return true;
  }

  Future<void> sendIdentity(String endpointId) async {
    final data = {'type': 'hello', 'senderId': myId, 'senderName': myName};

    try {
      await nearby.sendBytesPayload(
        endpointId,
        Uint8List.fromList(utf8.encode(jsonEncode(data))),
      );
    } catch (e) {
      showMessage('পরিচয় পাঠানো যায়নি: $e');
    }
  }

  void receiveMessage(String endpointId, Payload payload) async {
    if (payload.type != PayloadType.BYTES || payload.bytes == null) return;

    try {
      final data = jsonDecode(utf8.decode(payload.bytes!));
      if (data is! Map<String, dynamic>) return;

      final messageType = data['type']?.toString();
      if (messageType != null &&
          !['hello', 'group_invite', 'group'].contains(messageType)) {
        return;
      }
      if (messageType == null && !data.containsKey('text')) return;

      final senderId = data['senderId']?.toString() ?? '';
      final senderName = data['senderName']?.toString() ?? '';

      if (senderName.isNotEmpty) {
        peers[endpointId] = senderName;
      }

      if (senderId.isNotEmpty && senderId == myId) return;

      if (senderId.isNotEmpty) {
        peerIds[endpointId] = senderId;

        if (endpointId != senderId && chats.containsKey(endpointId)) {
          final oldMessages = chats.remove(endpointId)!;
          chats.putIfAbsent(senderId, () => []);
          chats[senderId]!.insertAll(0, oldMessages);
        }
      }

      if (data['type'] == 'hello') {
        await saveData();
        chatUpdates.value++;
        if (mounted) setState(() {});
        return;
      }

      if (data['type'] == 'group_invite') {
        final groupId = data['groupId']?.toString() ?? '';
        final groupName = data['groupName']?.toString().trim() ?? '';
        if (groupId.isEmpty || groupName.isEmpty || senderId.isEmpty) {
          return;
        }

        final rawMembers = data['memberIds'];
        if (rawMembers is! List) return;

        final members = rawMembers
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toSet();

        if (!members.contains(senderId)) return;

        final previousName = groupNames[groupId];
        groupNames[groupId] = groupName;

        groupMembers.putIfAbsent(groupId, () => <String>{});
        final oldCount = groupMembers[groupId]!.length;
        groupMembers[groupId]!.addAll(members);
        groupMembers[groupId]!.add(myId);

        final changed =
            previousName != groupName ||
            groupMembers[groupId]!.length != oldCount;

        chats.putIfAbsent(groupId, () => []);

        if (changed) {
          await saveData();
          chatUpdates.value++;
          if (mounted) setState(() {});
        }
        return;
      }

      if (data['type'] == 'group') {
        final groupId = data['groupId']?.toString() ?? '';
        final groupName = data['groupName']?.toString().trim() ?? '';
        final messageText = data['text']?.toString() ?? '';
        final messageId = data['messageId']?.toString() ?? '';

        if (groupId.isEmpty ||
            groupName.isEmpty ||
            senderId.isEmpty ||
            messageText.trim().isEmpty) {
          return;
        }

        final rawMembers = data['memberIds'];
        if (rawMembers is! List) return;

        final members = rawMembers
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toSet();

        if (!members.contains(senderId) || !members.contains(myId)) {
          return;
        }

        final previousName = groupNames[groupId];
        groupNames[groupId] = groupName;

        groupMembers.putIfAbsent(groupId, () => <String>{});
        final oldMemberCount = groupMembers[groupId]!.length;
        groupMembers[groupId]!.addAll(members);
        final membersChanged = groupMembers[groupId]!.length != oldMemberCount;

        chats.putIfAbsent(groupId, () => []);

        if (messageId.isNotEmpty &&
            chats[groupId]!.any((m) => m['messageId'] == messageId)) {
          if (membersChanged || previousName != groupName) {
            await saveData();
            chatUpdates.value++;
            if (mounted) setState(() {});
          }
          return;
        }

        chats[groupId]!.add({
          if (messageId.isNotEmpty) 'messageId': messageId,
          'text': messageText,
          'time': data['time'] ?? DateTime.now().toIso8601String(),
          'mine': false,
          'name': senderName.isNotEmpty ? senderName : 'অজানা ব্যবহারকারী',
          'isGroup': true,
        });

        await saveData();
        chatUpdates.value++;
        if (mounted) setState(() {});
        return;
      }

      final key = peerIds[endpointId] ?? endpointId;
      final peerName = senderName.isNotEmpty
          ? senderName
          : peers[endpointId] ?? 'অজানা ব্যবহারকারী';

      chats.putIfAbsent(key, () => []);
      final messageId = data['messageId']?.toString() ?? '';
      if (messageId.isNotEmpty &&
          chats[key]!.any((m) => m['messageId'] == messageId))
        return;
      chats[key]!.add({
        if (messageId.isNotEmpty) 'messageId': messageId,
        'text': data['text'] ?? '',
        'time': data['time'] ?? DateTime.now().toIso8601String(),
        'mine': false,
        'name': peerName,
      });

      await saveData();
      chatUpdates.value++;
      if (mounted) setState(() {});
    } catch (e) {
      showMessage('মেসেজ গ্রহণে সমস্যা: $e');
    }
  }

  Future<void> acceptPeer(String id) async {
    try {
      await nearby.acceptConnection(id, onPayLoadRecieved: receiveMessage);
    } catch (e) {
      connecting.remove(id);
      final failedAttempt = connectionAttempts.remove(id);
      if (failedAttempt != null) {
        activeConnectionAttempts.remove(failedAttempt);
      }
      connected.remove(id);
      debugPrint('Connection accept error ($id): $e');
      if (mounted) {
        setState(() {});
        showMessage('ফোনের Connection গ্রহণ করা যায়নি');
      }
    }
  }

  Future<void> startNearby() async {
    if (startingNearby || (advertising && discovering)) return;

    startingNearby = true;
    if (mounted) setState(() {});

    try {
      if (!await askPermissions()) return;

      if (myName.trim().isEmpty) {
        showMessage('আগে আপনার নাম লিখুন');
        return;
      }

      if (!advertising) {
        final started = await nearby.startAdvertising(
          myName,
          Strategy.P2P_CLUSTER,
          onConnectionInitiated: (id, info) async {
            peers[id] = info.endpointName;
            connecting.add(id);
            if (mounted) setState(() {});
            await acceptPeer(id);
          },
          onConnectionResult: (id, result) {
            connecting.remove(id);
            connectionAttempts.remove(id);
            if (result == Status.CONNECTED) {
              connected.add(id);
              peers[id] ??= 'Connected user';
              sendIdentity(id);
              status = 'সংযুক্ত';
            } else {
              status = 'সংযোগ ব্যর্থ: $result';
            }
            if (mounted) setState(() {});
          },
          onDisconnected: (id) {
            final oldAttempt = connectionAttempts.remove(id);
            if (oldAttempt != null) {
              activeConnectionAttempts.remove(oldAttempt);
            }
            connected.remove(id);
            connecting.remove(id);
            peers.remove(id);
            peerIds.remove(id);
            status = 'সংযোগ বিচ্ছিন্ন';
            if (mounted) setState(() {});
          },
          serviceId: 'com.grambondhu.app',
        );
        advertising = started;
        if (!started) {
          throw Exception('Advertising চালু হয়নি');
        }
      }

      if (!discovering) {
        final started = await nearby.startDiscovery(
          myName,
          Strategy.P2P_CLUSTER,
          onEndpointFound: (id, name, serviceId) {
            if (serviceId == 'com.grambondhu.app') {
              peers[id] = name;
              if (mounted) setState(() {});
            }
          },
          onEndpointLost: (id) {
            if (id != null && !connected.contains(id)) {
              peers.remove(id);
              peerIds.remove(id);
              if (mounted) setState(() {});
            }
          },
          serviceId: 'com.grambondhu.app',
        );
        discovering = started;
        if (!started) {
          throw Exception('ফোন খোঁজা চালু হয়নি');
        }
      }

      searching = true;
      status = 'ফোন খোঁজা হচ্ছে...';
    } catch (e) {
      debugPrint('Start Nearby error: $e');

      if (discovering) {
        try {
          await nearby.stopDiscovery();
        } catch (stopError) {
          debugPrint('Stop discovery error: $stopError');
        }
        discovering = false;
      }

      if (advertising) {
        try {
          await nearby.stopAdvertising();
        } catch (stopError) {
          debugPrint('Stop advertising error: $stopError');
        }
        advertising = false;
      }

      searching = false;
      status = 'চালু করতে সমস্যা হয়েছে';
      showMessage('Nearby চালু করা যায়নি: $e');
    } finally {
      startingNearby = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> stopNearby() async {
    if (startingNearby) return;

    startingNearby = true;
    if (mounted) setState(() {});

    var failed = false;

    if (discovering) {
      try {
        await nearby.stopDiscovery();
        discovering = false;
      } catch (e) {
        failed = true;
        debugPrint('Stop discovery error: $e');
      }
    }

    if (advertising) {
      try {
        await nearby.stopAdvertising();
        advertising = false;
      } catch (e) {
        failed = true;
        debugPrint('Stop advertising error: $e');
      }
    }

    searching = advertising || discovering;

    if (searching) {
      status = 'অনুসন্ধান সম্পূর্ণ বন্ধ হয়নি';
      showMessage('কিছু Nearby Service বন্ধ করা যায়নি');
    } else if (failed) {
      status = 'অনুসন্ধান বন্ধ';
    } else {
      status = 'অনুসন্ধান বন্ধ';
      showMessage('ফোন খোঁজা বন্ধ হয়েছে');
    }

    startingNearby = false;
    if (mounted) setState(() {});
  }

  Future<void> connectPeer(String id) async {
    if (connected.contains(id) || connecting.contains(id)) return;

    connecting.add(id);
    final attempt = ++connectionAttemptCounter;
    activeConnectionAttempts.add(attempt);
    connectionAttempts[id] = attempt;
    if (mounted) setState(() {});

    Future.delayed(const Duration(seconds: 20), () {
      if (!mounted || !activeConnectionAttempts.remove(attempt)) return;

      final expiredIds = connectionAttempts.entries
          .where((entry) => entry.value == attempt)
          .map((entry) => entry.key)
          .toList();

      for (final endpointId in expiredIds) {
        connectionAttempts.remove(endpointId);
        connecting.remove(endpointId);
      }

      status = 'সংযোগের সময় শেষ';
      setState(() {});
      showMessage('২০ সেকেন্ডেও ফোন Connect হয়নি');
    });

    try {
      await nearby.requestConnection(
        myName,
        id,
        onConnectionInitiated: (endpointId, info) async {
          if (!activeConnectionAttempts.contains(attempt)) return;

          connectionAttempts[endpointId] = attempt;
          connecting.add(endpointId);
          peers[endpointId] = info.endpointName;
          if (mounted) setState(() {});
          await acceptPeer(endpointId);
        },
        onConnectionResult: (endpointId, result) {
          final wasActive = activeConnectionAttempts.remove(attempt);
          if (!wasActive && result != Status.CONNECTED) return;

          final attemptIds = connectionAttempts.entries
              .where((entry) => entry.value == attempt)
              .map((entry) => entry.key)
              .toList();

          for (final attemptId in attemptIds) {
            connectionAttempts.remove(attemptId);
            connecting.remove(attemptId);
          }

          if (result == Status.CONNECTED) {
            connected.add(endpointId);
            sendIdentity(endpointId);
            status = 'সংযুক্ত';
            showMessage('ফোন সংযুক্ত হয়েছে');
          } else {
            connected.remove(endpointId);
            status = 'সংযোগ ব্যর্থ';
            showMessage('সংযোগ হয়নি');
          }

          if (mounted) setState(() {});
        },
        onDisconnected: (endpointId) {
          final oldAttempt = connectionAttempts.remove(endpointId);
          if (oldAttempt != null) {
            activeConnectionAttempts.remove(oldAttempt);
          }

          connected.remove(endpointId);
          connecting.remove(endpointId);
          peers.remove(endpointId);
          peerIds.remove(endpointId);

          if (mounted) setState(() {});
        },
      );
    } catch (e) {
      if (activeConnectionAttempts.remove(attempt)) {
        final attemptIds = connectionAttempts.entries
            .where((entry) => entry.value == attempt)
            .map((entry) => entry.key)
            .toList();

        for (final attemptId in attemptIds) {
          connectionAttempts.remove(attemptId);
          connecting.remove(attemptId);
        }
      }

      debugPrint('Connect error: $e');
      showMessage('ফোন Connect করা যায়নি');
      if (mounted) setState(() {});
    }
  }

  Future<bool> sendMessage(
    String endpointId,
    String peerKey,
    String text,
  ) async {
    if (!connected.contains(endpointId)) {
      showMessage('আগে ফোন Connect করুন');
      return false;
    }

    final now = DateTime.now().toIso8601String();
    final messageId = '$myId-${DateTime.now().microsecondsSinceEpoch}';
    final data = {
      'messageId': messageId,
      'senderId': myId,
      'senderName': myName,
      'text': text,
      'time': now,
    };

    try {
      await nearby.sendBytesPayload(
        endpointId,
        Uint8List.fromList(utf8.encode(jsonEncode(data))),
      );

      final stableKey = peerIds[endpointId] ?? peerKey;
      chats.putIfAbsent(stableKey, () => []);
      chats[stableKey]!.add({
        'messageId': messageId,
        'text': text,
        'time': now,
        'mine': true,
        'name': myName,
      });

      await saveData();
      chatUpdates.value++;
      if (mounted) setState(() {});
      return true;
    } catch (e) {
      showMessage('Message পাঠানো যায়নি: $e');
      return false;
    }
  }

  Future<bool> sendGroupMessage(String groupId, String text) async {
    final cleanText = text.trim();
    if (groupId.isEmpty || cleanText.isEmpty) return false;

    final members = Set<String>.from(groupMembers[groupId] ?? <String>{})
      ..add(myId);

    final recipients = connected.where((endpointId) {
      final remoteId = peerIds[endpointId] ?? endpointId;
      return remoteId != myId && members.contains(remoteId);
    }).toList();

    if (recipients.isEmpty) {
      showMessage('গ্রুপের কোনো সদস্য এখন Connect নেই');
      return false;
    }

    final now = DateTime.now().toIso8601String();
    final messageId = '$myId-${DateTime.now().microsecondsSinceEpoch}';

    final data = {
      'messageId': messageId,
      'type': 'group',
      'groupId': groupId,
      'groupName': groupNames[groupId] ?? 'Group',
      'memberIds': members.toList(),
      'senderId': myId,
      'senderName': myName,
      'text': cleanText,
      'time': now,
    };

    var accepted = 0;
    var failed = 0;

    for (final endpointId in recipients) {
      try {
        await nearby.sendBytesPayload(
          endpointId,
          Uint8List.fromList(utf8.encode(jsonEncode(data))),
        );
        accepted++;
      } catch (e) {
        failed++;
        debugPrint('Group send error ($endpointId): $e');
      }
    }

    if (accepted == 0) {
      showMessage('কোনো Connected সদস্যের কাছে পাঠানো যায়নি');
      return false;
    }

    chats.putIfAbsent(groupId, () => []);
    chats[groupId]!.add({
      'messageId': messageId,
      'text': cleanText,
      'time': now,
      'mine': true,
      'name': myName,
      'isGroup': true,
    });

    groupMembers[groupId] = members;
    await saveData();
    chatUpdates.value++;

    if (failed > 0) {
      showMessage('কিছু Connected সদস্যের কাছে পাঠানোর চেষ্টা ব্যর্থ হয়েছে');
    } else {
      showMessage('Connected সদস্যদের কাছে পাঠানোর অনুরোধ পাঠানো হয়েছে');
    }

    if (mounted) setState(() {});
    return true;
  }

  Future<void> openGroupChat(String groupId) async {
    final name = groupNames[groupId] ?? 'Group';
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          name: name,
          peerKey: groupId,
          send: (text) => sendGroupMessage(groupId, text),
          messages: () => chats[groupId] ?? [],
          updates: chatUpdates,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> createGroup() async {
    final available = connected.toList();
    if (available.isEmpty) {
      showMessage('আগে অন্তত একটি ফোন Connect করুন');
      return;
    }

    final nameController = TextEditingController();
    final selected = <String>{};

    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('নতুন Group তৈরি করুন'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Group-এর নাম'),
                ),
                const SizedBox(height: 12),
                const Text('সদস্য নির্বাচন করুন'),
                ...available.map((endpoint) {
                  final id = peerIds[endpoint] ?? endpoint;
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(peers[endpoint] ?? 'ব্যবহারকারী'),
                    value: selected.contains(id),
                    onChanged: (value) => refresh(() {
                      if (value == true) {
                        selected.add(id);
                      } else {
                        selected.remove(id);
                      }
                    }),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('বাতিল'),
            ),
            ElevatedButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty || selected.isEmpty) {
                  return;
                }
                Navigator.pop(dialogContext, Set<String>.from(selected));
              },
              child: const Text('Group তৈরি'),
            ),
          ],
        ),
      ),
    );

    final groupName = nameController.text.trim();
    nameController.dispose();

    if (result == null || groupName.isEmpty) return;

    final groupId = 'group_${myId}_${DateTime.now().microsecondsSinceEpoch}';

    groupNames[groupId] = groupName;
    groupMembers[groupId] = {...result, myId};
    chats[groupId] = [];

    await saveData();

    final invitation = {
      'type': 'group_invite',
      'groupId': groupId,
      'groupName': groupName,
      'memberIds': groupMembers[groupId]!.toList(),
      'senderId': myId,
      'senderName': myName,
    };

    var sentRequests = 0;
    var failedRequests = 0;

    for (final endpointId in connected.toList()) {
      final remoteId = peerIds[endpointId] ?? endpointId;
      if (!result.contains(remoteId)) continue;

      try {
        await nearby.sendBytesPayload(
          endpointId,
          Uint8List.fromList(utf8.encode(jsonEncode(invitation))),
        );
        sentRequests++;
      } catch (e) {
        failedRequests++;
        debugPrint('Group invitation error ($endpointId): $e');
      }
    }

    if (!mounted) return;
    setState(() {});

    if (sentRequests == 0) {
      showMessage('কোনো সদস্যের কাছে Invitation পাঠানো যায়নি');
    } else if (failedRequests > 0 || sentRequests < result.length) {
      showMessage('কিছু সদস্যের কাছে Invitation পাঠানোর চেষ্টা ব্যর্থ হয়েছে');
    } else {
      showMessage(
        'Connected সদস্যদের কাছে Invitation পাঠানোর অনুরোধ পাঠানো হয়েছে',
      );
    }

    await openGroupChat(groupId);
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    nearby.stopDiscovery();
    nearby.stopAdvertising();
    chatUpdates.dispose();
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
          IconButton(onPressed: editName, icon: const Icon(Icons.person)),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.wifi_tethering)),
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
                  onPressed: startingNearby
                      ? null
                      : (searching ? stopNearby : startNearby),
                  icon: Icon(searching ? Icons.stop_circle : Icons.search),
                  label: Text(
                    startingNearby
                        ? 'অপেক্ষা করুন...'
                        : searching
                        ? 'খোঁজা বন্ধ করুন'
                        : 'কাছের ফোন খুঁজুন',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: createGroup,
                  icon: const Icon(Icons.group_add),
                  label: const Text('নতুন Group'),
                ),
              ],
            ),
          ),
          if (groupNames.isNotEmpty) ...[
            const Divider(),
            const Padding(
              padding: EdgeInsets.all(10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'আপনার Group Chat',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ),
            ),
            ...groupNames.entries.map(
              (entry) => ListTile(
                leading: const CircleAvatar(child: Icon(Icons.groups)),
                title: Text(entry.value),
                subtitle: Text('${chats[entry.key]?.length ?? 0} টি মেসেজ'),
                onTap: () => openGroupChat(entry.key),
              ),
            ),
          ],
          const Divider(),
          if (peers.isNotEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('কাছের ব্যবহারকারী'),
            ),
          ...peers.entries.map(
            (entry) => ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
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
                            peerKey: peerIds[entry.key] ?? entry.key,
                            send: (text) => sendMessage(
                              entry.key,
                              peerIds[entry.key] ?? entry.key,
                              text,
                            ),
                            messages: () =>
                                chats[peerIds[entry.key] ?? entry.key] ?? [],
                            updates: chatUpdates,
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
              children: chats.entries
                  .where((entry) => !groupNames.containsKey(entry.key))
                  .map((entry) {
                    final list = entry.value;
                    final last = list.isEmpty
                        ? ''
                        : list.last['text'].toString();
                    final name = list.isEmpty
                        ? 'Saved Chat'
                        : list.last['name'].toString();

                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person)),
                      title: Text(name),
                      subtitle: Text(last),
                      onTap: () {
                        final endpoint = peers.keys.cast<String?>().firstWhere(
                          (id) =>
                              connected.contains(id) &&
                              (peerIds[id] == entry.key || id == entry.key),
                          orElse: () => null,
                        );

                        if (endpoint == null || !connected.contains(endpoint)) {
                          showMessage(
                            'এই Chat-এ মেসেজ পাঠাতে ফোনটি Connect করুন',
                          );
                          return;
                        }

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ChatPage(
                              name: name,
                              peerKey: entry.key,
                              send: (text) =>
                                  sendMessage(endpoint, entry.key, text),
                              messages: () => chats[entry.key] ?? [],
                              updates: chatUpdates,
                            ),
                          ),
                        ).then((_) => setState(() {}));
                      },
                    );
                  })
                  .toList(),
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
  final List<Map<String, dynamic>> Function() messages;
  final ValueListenable<int> updates;
  final Future<bool> Function(String) send;

  const ChatPage({
    super.key,
    required this.name,
    required this.peerKey,
    required this.messages,
    required this.updates,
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

    final sent = await widget.send(text);

    if (sent && mounted) {
      controller.clear();
      setState(() {});
    }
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
            child: AnimatedBuilder(
              animation: widget.updates,
              builder: (context, _) => ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(12),
                itemCount: widget.messages().length,
                itemBuilder: (context, index) {
                  final msg = widget
                      .messages()[widget.messages().length - 1 - index];
                  final mine = msg['mine'] == true;

                  return Align(
                    alignment: mine
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.all(12),
                      constraints: const BoxConstraints(maxWidth: 280),
                      decoration: BoxDecoration(
                        color: mine
                            ? Colors.green.shade100
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if ((msg['name'] ?? '').toString().isNotEmpty)
                            Text(
                              msg['name'].toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          Text(msg['text']?.toString() ?? ''),
                          const SizedBox(height: 4),
                          Text(
                            () {
                              final date = DateTime.tryParse(
                                msg['time']?.toString() ?? '',
                              );
                              if (date == null) return '';
                              return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                            }(),
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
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
