// lib/main.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/intl.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  MobileAds.instance.initialize();
  await FirebaseAuth.instance.signInAnonymously();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Earn Money',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final user = FirebaseAuth.instance.currentUser;
  int points = 0;
  StreamSubscription<DocumentSnapshot<Map<String,dynamic>>>? userSub;
  StreamSubscription<DocumentSnapshot<Map<String,dynamic>>>? settingsSub;

  // settings
  int taskReward = 10;
  int minWithdraw = 50;
  int maxWithdraw = 1000;
  bool withdrawEnabled = true;

  // rewarded ad
  RewardedAd? rewardedAd;
  bool adReady = false;

  @override
  void initState() {
    super.initState();
    if (user == null) return;
    // listen user points
    userSub = FirebaseFirestore.instance.collection('users').doc(user!.uid).snapshots().listen((snap) {
      if (snap.exists) {
        setState(() { points = (snap.data()?['points'] ?? 0) as int; });
      } else {
        FirebaseFirestore.instance.collection('users').doc(user!.uid).set({'points':0});
      }
    });
    // listen settings
    settingsSub = FirebaseFirestore.instance.collection('settings').doc('global').snapshots().listen((snap) {
      if (snap.exists) {
        final d = snap.data()!;
        setState(() {
          taskReward = (d['taskReward'] ?? taskReward) as int;
          minWithdraw = (d['minWithdraw'] ?? minWithdraw) as int;
          maxWithdraw = (d['maxWithdraw'] ?? maxWithdraw) as int;
          withdrawEnabled = (d['withdrawEnabled'] ?? withdrawEnabled) as bool;
        });
      }
    });
    _loadRewarded();
  }

  void _loadRewarded() {
    RewardedAd.load(
      adUnitId: 'ca-app-pub-3940256099942544/5224354917', // test
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          rewardedAd = ad;
          adReady = true;
          rewardedAd!.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) { ad.dispose(); _loadRewarded(); },
            onAdFailedToShowFullScreenContent: (ad, err) { ad.dispose(); _loadRewarded(); },
          );
        },
        onAdFailedToLoad: (err) { adReady = false; },
      ),
    );
  }

  void _showAdAndReward() {
    if (!adReady || rewardedAd == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ad not ready')));
      return;
    }
    rewardedAd!.show(onUserEarnedReward: (ad, reward) async {
      final ref = FirebaseFirestore.instance.collection('users').doc(user!.uid);
      await ref.update({'points': FieldValue.increment(taskReward)});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You earned \$taskReward points!')));
    });
    rewardedAd = null; adReady = false;
  }

  @override
  void dispose() {
    userSub?.cancel();
    settingsSub?.cancel();
    rewardedAd?.dispose();
    super.dispose();
  }

  String fmt(int v) => NumberFormat.decimalPattern().format(v);

  void _openWithdrawDialog() {
    if (!withdrawEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Withdrawals are currently disabled')));
      return;
    }
    final formKey = GlobalKey<FormState>();
    String method='bKash'; String mobile=''; int amount = minWithdraw;
    showDialog(context: context, builder: (c) {
      return AlertDialog(
        title: const Text('Withdraw Request'),
        content: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(value: method, items: const [
              DropdownMenuItem(value:'bKash', child: Text('bKash')),
              DropdownMenuItem(value:'Nagad', child: Text('Nagad')),
            ], onChanged: (v){ method = v ?? 'bKash'; }),
            TextFormField(decoration: const InputDecoration(labelText:'Mobile (11 digits)'), keyboardType: TextInputType.phone, onChanged: (v){ mobile=v.trim(); },
              validator: (v){ if ((v??'').trim().length<11) return 'Enter valid mobile'; return null; }),
            TextFormField(initialValue: amount.toString(), decoration: const InputDecoration(labelText:'Amount (points)'), keyboardType: TextInputType.number, onChanged: (v){ amount=int.tryParse(v)??0; },
              validator: (v){
                final val=int.tryParse(v??'')??0;
                if (val<minWithdraw) return 'Minimum is \$minWithdraw';
                if (val>maxWithdraw) return 'Maximum is \$maxWithdraw';
                if (val>points) return 'Not enough points';
                return null;
              }),
            const SizedBox(height:8),
            Text('Your balance: '+fmt(points)+' points', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
        actions: [
          TextButton(onPressed: (){ Navigator.of(c).pop(); }, child: const Text('Cancel')),
          ElevatedButton(onPressed: () async {
            if (!formKey.currentState!.validate()) return;
            final usersRef = FirebaseFirestore.instance.collection('users').doc(user!.uid);
            final withdraws = FirebaseFirestore.instance.collection('withdraw_requests');
            try {
              await FirebaseFirestore.instance.runTransaction((tx) async {
                final snapshot = await tx.get(usersRef);
                final current = (snapshot.data()?['points'] ?? 0) as int;
                if (current < amount) throw Exception('Not enough points');
                tx.update(usersRef, {'points': current - amount});
                final req = withdraws.doc();
                tx.set(req, {
                  'userId': user!.uid,
                  'method': method,
                  'mobile': mobile,
                  'amountPoints': amount,
                  'status':'pending',
                  'createdAt': FieldValue.serverTimestamp(),
                });
              });
              Navigator.of(c).pop();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Withdraw request created')));
            } catch (e) {
              Navigator.of(c).pop();
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: \$e')));
            }
          }, child: const Text('Submit')),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Earn Money'), actions: [
        Padding(padding: const EdgeInsets.only(right:12.0), child: Center(child: Text('Balance: '+fmt(points)))),
      ]),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(children: [
          Card(elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Watch rewarded ads', style: TextStyle(fontSize:18, fontWeight: FontWeight.bold)),
                const SizedBox(height:8),
                Text('Earn '+fmt(taskReward)+' points per video', style: const TextStyle(fontSize:16)),
                const SizedBox(height:4),
                Text('Min withdraw: '+fmt(minWithdraw)+' • Max withdraw: '+fmt(maxWithdraw)),
              ]),
              ElevatedButton.icon(onPressed: adReady? _showAdAndReward : null, icon: const Icon(Icons.play_circle), label: const Text('Watch')),
            ]),
          )),
          const SizedBox(height:16),
          Row(children: [
            Expanded(child: ElevatedButton.icon(onPressed: points>=minWithdraw? _openWithdrawDialog: null, icon: const Icon(Icons.account_balance_wallet), label: const Text('Withdraw'))),
            const SizedBox(width:12),
            ElevatedButton.icon(onPressed: (){ Navigator.of(context).push(MaterialPageRoute(builder:(c)=> const WithdrawHistoryPage())); }, icon: const Icon(Icons.history), label: const Text('History')),
          ]),
          const SizedBox(height:16),
          Expanded(child: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
            stream: FirebaseFirestore.instance.collection('withdraw_requests').where('userId', isEqualTo: user!.uid).orderBy('createdAt', descending: true).limit(50).snapshots(),
            builder: (context, snap){
              if (!snap.hasData) return const SizedBox();
              final docs = snap.data!.docs;
              if (docs.isEmpty) return const Center(child: Text('No requests yet'));
              return ListView.builder(itemCount: docs.length, itemBuilder: (context, idx){
                final d = docs[idx].data();
                final status = d['status'] ?? 'pending';
                final created = (d['createdAt'] as Timestamp?)?.toDate();
                return ListTile(title: Text('\${d['amountPoints']} pts — \${d['method']}'), subtitle: Text('Status: \$status • \${created!=null?created.toLocal().toString().split('.')[0]:''}'));
              });
            },
          )),
        ]),
      ),
    );
  }
}

class WithdrawHistoryPage extends StatelessWidget {
  const WithdrawHistoryPage({super.key});
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Withdraw History')),
      body: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
        stream: FirebaseFirestore.instance.collection('withdraw_requests').where('userId', isEqualTo: user!.uid).orderBy('createdAt', descending: true).snapshots(),
        builder: (context, snap){
          if (!snap.hasData) return const SizedBox();
          final docs = snap.data!.docs;
          if (docs.isEmpty) return const Center(child: Text('No withdraw history'));
          return ListView(children: docs.map((doc){
            final d=doc.data();
            final created=(d['createdAt'] as Timestamp?)?.toDate();
            return Card(child: ListTile(title: Text('\${d['amountPoints']} points'), subtitle: Text('Status: \${d['status']} • \${created!=null?created.toLocal().toString().split('.')[0]:''}')));
          }).toList());
        },
      ),
    );
  }
}
