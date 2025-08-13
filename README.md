Earn Money - Ready project with Admin Settings
----------------------------------------------
What's new:
- Admin-controlled settings stored in Firestore at document: `settings/global`
  fields: taskReward (int), minWithdraw (int), maxWithdraw (int), withdrawEnabled (bool)
- Flutter app reads those settings in real-time and awards points using taskReward
- Admin web panel can update settings, view withdraw requests, and mark paid
Before building:
1. Create Firebase project, add Android app (package com.example.earn_money)
2. Download google-services.json and put into android/app/
3. Enable Anonymous Auth and create Firestore in test mode for development
4. For web admin: copy Firebase web config into web_admin/firebase-config.js
5. Replace AdMob test IDs in lib/main.dart or AndroidManifest for production
Build locally:
  flutter pub get
  flutter build apk --release
