// SPDX-License-Identifier: AGPL-3.0-only
// Google Play ekran görüntüleri için Android TV köprüsünün (window.AndroidTV) ve bilgisayar bağlantısının taklidi.
// scripts/play-screenshots.sh bunu TV sayfasının (tv-webos + tv-android/platform.js) önüne koyar; sayfa olduğu gibi çalışır.
// Adres: index.html?lang=tr|en&state=waiting|demo|subtitle|stacked|panel&version=<TV sürümü>
// Altyazılı durumlarda sayfanın altına, TV'deki HDMI katmanının yerine, uygulamanın çizdiği gün batımı sahnesi konur (oyun
// görüntüsü değil).
(function () {
  'use strict';

  var query = {};
  location.search.slice(1).split('&').forEach(function (pair) {
    var parts = pair.split('=');
    if (parts[0]) query[parts[0]] = decodeURIComponent(parts[1] || '');
  });
  var state = query.state || 'waiting';
  var SERVER = 'http://192.168.1.20:8787';
  var connected = state === 'subtitle' || state === 'stacked' || state === 'panel';

  Object.defineProperty(navigator, 'language', { get: function () { return query.lang || 'en'; } });
  try { localStorage.clear(); } catch (e) { /* yok */ }

  window.AndroidTV = {
    isOverlay: function () { return false; },
    appVersion: function () { return query.version || ''; },
    launchParams: function () { return connected ? JSON.stringify({ server: SERVER, hdmi: 1 }) : ''; },
    showHdmi: function () { setTimeout(function () { window.__onHdmiStatus('playing'); }, 10); },
    consolePort: function () { return 1; },
    pickPort: function () { return '1:console'; },
    chooseInput: function () {},
    forgetInput: function () {},
    localAddress: function () { return ''; },
    exit: function () {},
    setDisplayMode: function () {}
  };

  // HDMI katmanının yerine gün batımı (Mac, Windows ve telefonlardaki canlı önizlemeyle aynı sahne).
  function scene() {
    var rays = '';
    for (var i = -9; i <= 9; i += 2) {
      var a = (i * 9 - 90) * Math.PI / 180, b = ((i + 1) * 9 - 90) * Math.PI / 180;
      rays += 'M1260 640L' + (1260 + 1900 * Math.cos(a)) + ' ' + (640 + 1900 * Math.sin(a)) + 'L' + (1260 + 1900 * Math.cos(b)) + ' ' + (640 + 1900 * Math.sin(b)) + 'Z';
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1920 1080" preserveAspectRatio="none"><defs>' +
      '<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1f1a2b"/><stop offset=".45" stop-color="#5b3442"/>' +
      '<stop offset=".8" stop-color="#b9653f"/><stop offset="1" stop-color="#e59a55"/></linearGradient>' +
      '<radialGradient id="s" cx="1260" cy="640" r="760" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#ffd58a" stop-opacity=".75"/>' +
      '<stop offset="1" stop-color="#ffb060" stop-opacity="0"/></radialGradient>' +
      '<linearGradient id="y" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4a3420"/><stop offset="1" stop-color="#17130f"/></linearGradient></defs>' +
      '<path fill="url(#g)" d="M0 0H1920V705H0Z"/><path fill="#ffd9a0" fill-opacity=".045" d="' + rays + '"/>' +
      '<path fill="url(#s)" d="M0 0H1920V705H0Z"/><circle cx="1260" cy="655" r="92" fill="#ffe3b0"/>' +
      '<path fill="#5a3340" d="M0 600C190 520 330 520 470 585S760 690 930 625 1210 560 1400 640 1720 560 1920 590V705H0Z"/>' +
      '<path fill="#33222e" d="M0 660C220 590 380 640 560 672S900 690 1090 655 1420 690 1600 640 1810 640 1920 655V705H0Z"/>' +
      '<path fill="#0d0c10" d="M0 704H1920V1080H0Z"/><path fill="url(#y)" d="M1254 704H1266L1700 1080H640Z"/></svg>';
  }
  if (state === 'subtitle' || state === 'stacked') {
    document.documentElement.style.background = '#0d0c10 url("data:image/svg+xml,' + encodeURIComponent(scene()) + '") center / 100% 100% no-repeat';
  }

  // Bilgisayardaki CouchSubs'ın gönderdiği olaylar (SSE). Cümleler deneme modununkidir; konuşanlar dört platformun
  // mağaza görüntüleriyle aynı.
  var LINES = ['Jason: Köprü yıkılmış. Karşıya geçmek için başka bir yol lazım.', 'Lucia: Yanımdan ayrılma ve sesini alçak tut.'];
  var SPEAKERS = [{ name: 'Lucia', color: '#4DD9E8' }, { name: 'Jason', color: '#FF7A6B' }];
  function line(text, duration) { return { data: JSON.stringify({ text: text, duration: duration, speakerNames: SPEAKERS }) }; }
  function FakeSource(url) {
    var self = this;
    this.url = url;
    this.readyState = 0;
    this.listeners = {};
    setTimeout(function () {
      self.readyState = 1;
      if (self.onopen) self.onopen({});
      self.emit('open', {});
      self.emit('style', { data: '{}' });
      // Hızlı konuşma: ikinci satır 1,5 sn içinde gelir, önceki üstte soluk kalır. Görüntü bu sırada alınır
      // (play-screenshots.sh'teki --virtual-time-budget sonunda; önceki satır ikinciden 1,5 sn sonra kalkar).
      if (state === 'stacked') {
        setTimeout(function () {
          self.emit('subtitle', line(LINES[0], 8000));
        }, 1200);
        setTimeout(function () {
          self.emit('subtitle', line(LINES[1], 8000));
        }, 1700);
      }
      if (state === 'subtitle') setTimeout(function () { self.emit('subtitle', line(LINES[1], 8000)); }, 1200);
      if (state === 'panel') self.emit('subtitle', line(LINES[1], 1));
    }, 50);
  }
  FakeSource.prototype.addEventListener = function (name, fn) { (this.listeners[name] = this.listeners[name] || []).push(fn); };
  FakeSource.prototype.emit = function (name, event) { (this.listeners[name] || []).forEach(function (fn) { fn(event); }); };
  FakeSource.prototype.close = function () { this.readyState = 2; };
  window.EventSource = FakeSource;

  // Ağ yok: sayfanın ev ağındaki aramaları hemen sonuçsuz döner; bağlı durumlarda yalnız taklit bilgisayar yanıt verir. Gerçek
  // istek çekimi bekletir (Chrome'un sanal saati yanıtlanmayan istekte durur) ve bu bilgisayarın ağını tarardı.
  function FakeRequest() { this.readyState = 0; this.status = 0; this.responseText = ''; }
  FakeRequest.prototype.open = function (method, url) { this.readyState = 1; this.url = String(url); };
  FakeRequest.prototype.setRequestHeader = function () {};
  FakeRequest.prototype.getResponseHeader = function () { return null; };
  FakeRequest.prototype.abort = function () { this.aborted = true; };
  FakeRequest.prototype.send = function () {
    var self = this;
    setTimeout(function () {
      if (self.aborted) return;
      self.readyState = 4;
      var answered = connected && self.url.indexOf(SERVER) === 0;
      if (answered) {
        self.status = 200;
        if (self.url.indexOf('/hello') > 0) self.responseText = '{"app":"couchsubs","live":1}';
      }
      if (self.onreadystatechange) self.onreadystatechange();
      if (answered ? self.onload : self.onerror) (answered ? self.onload : self.onerror).call(self, {});
      if (self.onloadend) self.onloadend({});
    }, 20);
  };
  window.XMLHttpRequest = FakeRequest;

  function key(code) {
    var event = new Event('keydown', { cancelable: true });
    event.keyCode = code;
    document.dispatchEvent(event);
  }

  window.addEventListener('load', function () {
    setTimeout(function () {
      if (state === 'demo') key(406);
      // Bağlanınca panel birkaç saniye kendiliğinden açık kalır (panel durumu bunu gösterir); altyazı görüntüsünde kapatılır.
      if (state === 'subtitle' || state === 'stacked') key(404);
    }, 300);
  });
})();
