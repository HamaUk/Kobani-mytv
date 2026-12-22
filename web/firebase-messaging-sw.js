importScripts('https://www.gstatic.com/firebasejs/10.11.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.11.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: "AIzaSyB8fjXT08Skr_cW_XUGsQFHkchsYcio-Ss",
  authDomain: "brusk-2a7de.firebaseapp.com",
  databaseURL: "https://brusk-2a7de-default-rtdb.asia-southeast1.firebasedatabase.app",
  projectId: "brusk-2a7de",
  storageBucket: "brusk-2a7de.firebasestorage.app"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  console.log('[firebase-messaging-sw.js] Received background message ', payload);
  const notificationTitle = payload.notification.title;
  const notificationOptions = {
    body: payload.notification.body,
    icon: '/icons/Icon-192.png'
  };

  self.registration.showNotification(notificationTitle, notificationOptions);
});
