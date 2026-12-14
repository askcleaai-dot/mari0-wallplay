/**
 * Client WallPlay, protocole 1.
 * Même conversation que @wallplay/client (dépôt mappingprojo, sdk/client-ts) :
 * le jeu lit #wallplay=<url>&token=… dans l'adresse, envoie hello, puis ready / end / bye.
 * Aucune dépendance, aucun accès au code de la plateforme.
 */
(function (global) {
  var PROTOCOL = 1;
  var NEUTRAL = {
    axes: { moveX: 0, moveY: 0, aimX: 0, aimY: 0 },
    buttons: { jump: false, fire: false, action: false, alt: false, fire2: false, action2: false },
    pointer: null,
  };

  function connection() {
    var params = new URLSearchParams(location.hash.slice(1));
    var url = params.get('wallplay');
    var token = params.get('token');
    return url && token ? { url: url, token: token } : null;
  }

  function WallPlayClient(options) {
    this.gameId = options.gameId;
    this.gameVersion = options.gameVersion;
    this.socket = null;
    this.started = false;
    this.paused = false;
    this.ended = false;
    this.level = null;
    this.inputs = {};
    this.listeners = {};
  }

  WallPlayClient.prototype.on = function (type, fn) {
    (this.listeners[type] || (this.listeners[type] = [])).push(fn);
  };

  WallPlayClient.prototype.emit = function (type, a, b) {
    var list = this.listeners[type] || [];
    for (var i = 0; i < list.length; i++) list[i](a, b);
  };

  WallPlayClient.prototype.send = function (message) {
    if (this.socket && this.socket.readyState === 1) this.socket.send(JSON.stringify(message));
  };

  WallPlayClient.prototype.connect = function () {
    var self = this;
    var info = connection();
    if (!info) return Promise.reject(new Error('Pas lancé par WallPlay (adresse sans #wallplay= et token=).'));
    return new Promise(function (resolve, reject) {
      var ws = new WebSocket(info.url);
      self.socket = ws;
      var welcomed = false;
      ws.onopen = function () {
        self.send({
          type: 'hello',
          protocol: PROTOCOL,
          token: info.token,
          gameId: self.gameId,
          gameVersion: self.gameVersion,
        });
      };
      ws.onerror = function () {
        if (!welcomed) reject(new Error('Connexion à WallPlay impossible.'));
      };
      ws.onclose = function () {
        self.socket = null;
        if (!welcomed) reject(new Error('WallPlay a fermé la connexion.'));
        self.emit('close');
      };
      ws.onmessage = function (event) {
        if (typeof event.data !== 'string') return;
        var msg;
        try { msg = JSON.parse(event.data); } catch (e) { return; }
        if (!msg || typeof msg.type !== 'string') return;
        if (msg.type === 'welcome') {
          welcomed = true;
          resolve();
        }
        self.handle(msg);
      };
    });
  };

  WallPlayClient.prototype.handle = function (msg) {
    if (msg.type === 'level') {
      this.level = msg.level;
      this.emit('level', msg.level);
    } else if (msg.type === 'start') {
      this.started = true;
      this.emit('start');
    } else if (msg.type === 'input') {
      var buttons = msg.buttons || {};
      this.inputs[msg.player] = {
        axes: msg.axes,
        buttons: {
          jump: !!buttons.jump,
          fire: !!buttons.fire,
          action: !!buttons.action,
          alt: !!buttons.alt,
          fire2: !!buttons.fire2,
          action2: !!buttons.action2,
        },
        pointer: msg.pointer || null,
      };
      this.emit('input', msg.player, this.inputs[msg.player]);
    } else if (msg.type === 'pause') {
      this.paused = true;
      this.emit('pause');
    } else if (msg.type === 'resume') {
      this.paused = false;
      this.emit('resume');
    } else if (msg.type === 'stop') {
      this.emit('stop', msg.reason);
    }
  };

  WallPlayClient.prototype.inputOf = function (player) {
    return this.inputs[player] || NEUTRAL;
  };

  WallPlayClient.prototype.ready = function () { this.send({ type: 'ready' }); };
  WallPlayClient.prototype.state = function (update) { this.send({ type: 'state', scores: update.scores, status: update.status }); };
  WallPlayClient.prototype.end = function (scores, winner) {
    if (this.ended) return;
    this.ended = true;
    this.send({ type: 'end', scores: scores, winner: winner });
  };
  WallPlayClient.prototype.bye = function () {
    this.send({ type: 'bye' });
    if (this.socket) this.socket.close();
  };

  global.WallPlayClient = WallPlayClient;
})(window);
