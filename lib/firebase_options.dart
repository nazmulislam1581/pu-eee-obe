// Firebase settings for LOCAL testing only.
//
// A site deployed on Firebase Hosting reads its settings automatically from
// /__/firebase/init.json, so you do NOT need to edit this file to deploy.
// To run locally with `flutter run -d chrome`, either run `flutterfire configure`
// (it overwrites this file) or copy the values from
// Firebase console > Project settings > Your apps > Web app > SDK setup and configuration.
import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'REPLACE_WITH_API_KEY',
    appId: 'REPLACE_WITH_APP_ID',
    messagingSenderId: 'REPLACE_WITH_SENDER_ID',
    projectId: 'REPLACE_WITH_PROJECT_ID',
    authDomain: 'REPLACE_WITH_PROJECT_ID.firebaseapp.com',
    storageBucket: 'REPLACE_WITH_PROJECT_ID.appspot.com',
  );

  static FirebaseOptions get currentPlatform => web;
}
