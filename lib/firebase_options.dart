// Firebase web settings for the project "pu-eee-obe".
//
// These values are public identifiers, not secrets: every visitor's browser receives them.
// Data is protected by Firebase Authentication and firestore.rules, not by hiding this file.
//
// On Firebase Hosting the site reads its settings from /__/firebase/init.json instead,
// so this file is only used on other hosts (for example GitHub Pages) and for local runs.
import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAzNbRLzapRh23sOrxiPA_5gXY-dkVSkfA',
    appId: '1:325328683593:web:6bd56c5ee06102bf547598',
    messagingSenderId: '325328683593',
    projectId: 'pu-eee-obe',
    authDomain: 'pu-eee-obe.firebaseapp.com',
    storageBucket: 'pu-eee-obe.firebasestorage.app',
  );

  static FirebaseOptions get currentPlatform => web;
}
