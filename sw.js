// Service worker بسيط: بيسمح بعرض الإشعارات ويفتح التطبيق لما تضغطي على الإشعار
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    for (const c of list) { if ('focus' in c) return c.focus(); }
    return self.clients.openWindow('./');
  }));
});
// جاهز لإشعارات الـ Push الحقيقية لو اتفعّلت لاحقًا
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (x) {}
  e.waitUntil(self.registration.showNotification(d.title || 'الأنشطة الطلابية', { body: d.body || '', icon: 'icon-192.png', dir: 'rtl', lang: 'ar' }));
});
