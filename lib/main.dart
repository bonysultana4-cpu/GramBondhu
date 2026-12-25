import 'package:flutter/material.dart';

void main() {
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
        colorSchemeSeed: Colors.green,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
        title: const Text(
          'GramBondhu',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: const [
          Icon(Icons.notifications_outlined),
          SizedBox(width: 15),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'স্বাগতম GramBondhu-তে!',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'আপনার গ্রামের মানুষের সাথে যুক্ত থাকুন।',
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 25),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Column(
                children: [
                  Icon(Icons.location_on,
                      color: Colors.green, size: 45),
                  SizedBox(height: 10),
                  Text(
                    'আপনার আশেপাশের মানুষ',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 5),
                  Text('১ কিলোমিটারের মধ্যে সদস্য খুঁজুন'),
                ],
              ),
            ),

            const SizedBox(height: 25),
            const Text(
              'যোগাযোগ করুন',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 15),

            featureCard(
              context,
              Icons.chat,
              'মেসেজ চ্যাট',
              'গ্রামের মানুষের সাথে কথা বলুন',
            ),
            featureCard(
              context,
              Icons.call,
              'অডিও কল',
              'সরাসরি কথা বলুন',
            ),
            featureCard(
              context,
              Icons.video_call,
              'ভিডিও কল',
              'ভিডিওতে কথা বলুন',
            ),
            featureCard(
              context,
              Icons.groups,
              'গ্রুপ চ্যাট',
              'সবাই মিলে আড্ডা দিন',
            ),
            featureCard(
              context,
              Icons.person,
              'আমার প্রোফাইল',
              'নিজের তথ্য দেখুন',
            ),
          ],
        ),
      ),
    );
  }

  Widget featureCard(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.green.shade50,
          child: Icon(icon, color: Colors.green),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$title - পরবর্তী ধাপে তৈরি হবে')),
          );
        },
      ),
    );
  }
}
