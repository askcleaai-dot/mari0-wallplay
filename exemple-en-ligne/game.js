/**
 * Étoile murale — jeu web de départ, sans le code de mappingprojo.
 * Fond noir (transparent sur le mur). Les formes du niveau sont des pixels du projecteur.
 */
var WIN = 3;
var canvas = document.getElementById('game');
var ctx = canvas.getContext('2d');
var client = new WallPlayClient({ gameId: 'etoile-mur', gameVersion: '0.1.0' });
var world = null;

function shapes(level, role) {
  var out = [];
  for (var i = 0; i < level.shapes.length; i++) if (level.shapes[i].role === role) out.push(level.shapes[i]);
  return out;
}

function inside(point, polygon) {
  var hit = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    var a = polygon[i];
    var b = polygon[j];
    if ((a.y > point.y) !== (b.y > point.y) && point.x < ((b.x - a.x) * (point.y - a.y)) / (b.y - a.y) + a.x) hit = !hit;
  }
  return hit;
}

function inAny(point, polygons) {
  for (var i = 0; i < polygons.length; i++) if (inside(point, polygons[i])) return true;
  return false;
}

function center(polygon) {
  var x = 0;
  var y = 0;
  for (var i = 0; i < polygon.length; i++) { x += polygon[i].x; y += polygon[i].y; }
  return { x: x / polygon.length, y: y / polygon.length };
}

function build(level) {
  canvas.width = level.output.width;
  canvas.height = level.output.height;
  var playable = shapes(level, 'playable')[0];
  var field = playable.polygons[0];
  for (var i = 1; i < playable.polygons.length; i++) if (playable.polygons[i].length > field.length) field = playable.polygons[i];
  var radius = Math.max(8, playable.bounds.width * 0.015);
  var solids = shapes(level, 'obstacle').concat(shapes(level, 'forbidden'));
  var solidPolys = [];
  for (var s = 0; s < solids.length; s++) solidPolys = solidPolys.concat(solids[s].polygons);
  var goals = shapes(level, 'goal').map(function (shape) {
    return { polygons: shape.polygons, readyAt: 0 };
  });
  var spawns = shapes(level, 'spawn');
  var mid = center(field);
  var balls = level.players.map(function (player, index) {
    var spawn = spawns[index % Math.max(1, spawns.length)];
    var p = spawn ? center(spawn.polygons[0]) : { x: mid.x + (index - (level.players.length - 1) / 2) * radius * 4, y: mid.y };
    return { player: player.index, color: player.color, p: p, score: 0 };
  });
  return { field: field, solids: solidPolys, goals: goals, balls: balls, radius: radius, speed: playable.bounds.width * 0.35, over: false };
}

function scores(w) {
  return w.balls.map(function (b) { return { player: b.player, score: b.score }; });
}

function finish(w) {
  if (w.over) return;
  w.over = true;
  var best = 0;
  for (var i = 0; i < w.balls.length; i++) if (w.balls[i].score > best) best = w.balls[i].score;
  var leaders = w.balls.filter(function (b) { return b.score === best; });
  client.end(scores(w), leaders.length === 1 ? leaders[0].player : null);
}

function step(w, dt, now) {
  for (var i = 0; i < w.balls.length; i++) {
    var ball = w.balls[i];
    var input = client.inputOf(ball.player);
    var next = {
      x: ball.p.x + input.axes.moveX * w.speed * dt,
      y: ball.p.y + input.axes.moveY * w.speed * dt,
    };
    if (inAny(next, [w.field]) && !inAny(next, w.solids)) ball.p = next;
    for (var g = 0; g < w.goals.length; g++) {
      var star = w.goals[g];
      if (now < star.readyAt || !inAny(ball.p, star.polygons)) continue;
      star.readyAt = now + 2000;
      ball.score += 1;
      client.state({ scores: scores(w), status: 'Premier à ' + WIN });
      if (ball.score >= WIN) finish(w);
    }
  }
}

function draw(w, now) {
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.fillStyle = '#5b6577';
  for (var s = 0; s < w.solids.length; s++) {
    var poly = w.solids[s];
    ctx.beginPath();
    ctx.moveTo(poly[0].x, poly[0].y);
    for (var p = 1; p < poly.length; p++) ctx.lineTo(poly[p].x, poly[p].y);
    ctx.closePath();
    ctx.fill();
  }
  for (var g = 0; g < w.goals.length; g++) {
    var star = w.goals[g];
    var c = center(star.polygons[0]);
    ctx.fillStyle = now >= star.readyAt ? '#ffd23b' : '#5a4a20';
    ctx.beginPath();
    ctx.arc(c.x, c.y, w.radius * 1.4, 0, Math.PI * 2);
    ctx.fill();
  }
  for (var b = 0; b < w.balls.length; b++) {
    ctx.fillStyle = w.balls[b].color;
    ctx.beginPath();
    ctx.arc(w.balls[b].p.x, w.balls[b].p.y, w.radius, 0, Math.PI * 2);
    ctx.fill();
  }
}

var last = performance.now();
function frame(now) {
  var dt = Math.min(0.05, (now - last) / 1000);
  last = now;
  if (world && client.started && !client.paused && !world.over) step(world, dt, now);
  if (world) draw(world, now);
  requestAnimationFrame(frame);
}

client.on('level', function (level) {
  world = build(level);
  client.ready();
});
client.on('stop', function () {
  if (world && client.started) finish(world);
  client.bye();
});

requestAnimationFrame(frame);
client.connect().catch(function (error) {
  ctx.fillStyle = '#fff';
  ctx.font = '20px sans-serif';
  ctx.fillText(error.message, 24, 48);
});
