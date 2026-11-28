/*
 * Sum10 game engine (pure logic, no UI).
 * Everything it does is driven by the config file (levels.json):
 * grid size, operation, target, tile values, goal type, time and move limits,
 * scoring and economy. Runs in the browser and in Node (for balancing sims).
 */
(function (root) {
  'use strict';

  // ---------- Operations (add new ones here, levels pick them by key) ----------
  const OPERATIONS = {
    sum:        { symbol: '+', label: 'Add',      fn: (a, b) => a + b },
    difference: { symbol: '-', label: 'Subtract', fn: (a, b) => Math.abs(a - b) },
    product:    { symbol: '×', label: 'Multiply', fn: (a, b) => a * b },
  };

  // ---------- Seeded random ----------
  function makeRng(seed) {
    let s = (seed >>> 0) || 1;
    return function () {
      s = (s + 0x6D2B79F5) >>> 0;
      let t = s;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  const pick = (rng, arr) => arr[Math.floor(rng() * arr.length)];

  // ---------- Config resolution ----------
  function resolveLevel(config, levelId) {
    const raw = config.levels.find(l => l.id === levelId);
    if (!raw) throw new Error('Unknown level ' + levelId);
    const d = config.levelDefaults || {};
    const L = Object.assign({}, d, raw);
    L.goal = Object.assign({}, d.goal || {}, raw.goal || {});
    L.refill = raw.refill !== undefined ? raw.refill : L.goal.type !== 'clear';
    const op = OPERATIONS[L.operation];
    if (!op) throw new Error('Unknown operation ' + L.operation);
    L.opFn = op.fn;
    L.opSymbol = op.symbol;
    const minV = L.minTile != null ? L.minTile : 1;
    const maxV = L.maxTile != null ? L.maxTile : Math.max(9, L.target);
    const candidates = L.tileValues || range(minV, maxV);
    L.pool = candidates.filter(v => candidates.some(w => op.fn(v, w) === L.target));
    if (!L.pool.length) throw new Error('Level ' + levelId + ': no tile values can reach target ' + L.target);
    if (L.goal.type === 'clear' && (L.rows * L.cols) % 2) throw new Error('Level ' + levelId + ': clear goal needs an even number of cells');
    L.rewardCoins = raw.rewardCoins != null ? raw.rewardCoins : config.economy.levelCompleteCoins;
    return L;
  }
  function range(a, b) { const r = []; for (let i = a; i <= b; i++) r.push(i); return r; }

  // ---------- Game ----------
  function Game(config, levelId, seed) {
    this.config = config;
    this.level = resolveLevel(config, levelId);
    this.rng = makeRng(seed != null ? seed : Date.now());
    this.nextId = 1;
    const L = this.level;
    this.rows = L.rows; this.cols = L.cols;
    this.score = 0; this.matches = 0; this.moves = 0;
    this.combo = 0; this.multiplier = 1; this.lastMatchAt = -Infinity;
    this.elapsed = 0;
    this.timeLeft = L.timeLimitSec || null;
    this.movesLeft = L.moveLimit || null;
    this.status = 'playing'; // playing | won | lost
    this.lostReason = null;
    this.grid = new Array(this.rows * this.cols).fill(null);
    if (L.goal.type === 'clear') this._fillClearBoard(); else this._fillRandomBoard();
  }

  Game.prototype._tile = function (v) { return { id: this.nextId++, v: v }; };
  Game.prototype.idx = function (r, c) { return r * this.cols + c; };
  Game.prototype.rc = function (i) { return [Math.floor(i / this.cols), i % this.cols]; };

  Game.prototype.neighbors = function (i) {
    const [r, c] = this.rc(i), out = [];
    const diag = this.config.rules && this.config.rules.adjacency === 'eight';
    for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
      if (!dr && !dc) continue;
      if (!diag && dr && dc) continue;
      const rr = r + dr, cc = c + dc;
      if (rr >= 0 && rr < this.rows && cc >= 0 && cc < this.cols) out.push(this.idx(rr, cc));
    }
    return out;
  };

  Game.prototype.partnersOf = function (v) {
    const L = this.level;
    return L.pool.filter(w => L.opFn(v, w) === L.target);
  };

  Game.prototype.isValidPair = function (i, j) {
    const a = this.grid[i], b = this.grid[j];
    if (!a || !b || i === j) return false;
    if (this.neighbors(i).indexOf(j) < 0) return false;
    return this.level.opFn(a.v, b.v) === this.level.target;
  };

  // Clear boards: random domino tiling, every domino gets a valid pair, so the board is always solvable.
  Game.prototype._fillClearBoard = function () {
    const n = this.grid.length, owner = new Array(n).fill(-1), rng = this.rng, self = this;
    const pairs = [];
    (function place(k) {
      let i = owner.indexOf(-1);
      if (i < 0) return true;
      const [r, c] = self.rc(i);
      const opts = [];
      if (c + 1 < self.cols && owner[i + 1] < 0) opts.push(i + 1);
      if (r + 1 < self.rows && owner[i + self.cols] < 0) opts.push(i + self.cols);
      if (rng() < 0.5) opts.reverse();
      for (const j of opts) {
        owner[i] = owner[j] = k; pairs.push([i, j]);
        if (place(k + 1)) return true;
        owner[i] = owner[j] = -1; pairs.pop();
      }
      return false;
    })(0);
    for (const [i, j] of pairs) {
      const a = pick(rng, this.level.pool), b = pick(rng, this.partnersOf(a));
      this.grid[i] = this._tile(a); this.grid[j] = this._tile(b);
    }
  };

  Game.prototype._fillRandomBoard = function () {
    for (let i = 0; i < this.grid.length; i++) this.grid[i] = this._tile(pick(this.rng, this.level.pool));
    this._ensureMoves(this.grid.map((_, i) => i));
  };

  // Guarantees at least `minMovesOnBoard` valid pairs by rewriting freshly spawned tiles.
  Game.prototype._ensureMoves = function (fresh) {
    const want = (this.config.rules && this.config.rules.minMovesOnBoard) || 1;
    let guard = 0;
    while (this.allMoves().length < want && guard++ < 50) {
      const i = fresh.length ? pick(this.rng, fresh) : Math.floor(this.rng() * this.grid.length);
      const j = pick(this.rng, this.neighbors(i));
      if (!this.grid[j]) continue;
      this.grid[i] = this._tile(pick(this.rng, this.partnersOf(this.grid[j].v)));
    }
  };

  Game.prototype.allMoves = function () {
    const out = [];
    for (let i = 0; i < this.grid.length; i++) for (const j of this.neighbors(i)) if (j > i && this.isValidPair(i, j)) out.push([i, j]);
    return out;
  };

  // Bipartite matching on remaining tiles: tells us if a clear board can still be fully cleared.
  Game.prototype.solveClear = function () {
    const left = [], match = {};
    for (let i = 0; i < this.grid.length; i++) {
      if (!this.grid[i]) continue;
      const [r, c] = this.rc(i);
      if ((r + c) % 2 === 0) left.push(i);
    }
    const remaining = this.grid.filter(Boolean).length;
    if (left.length * 2 !== remaining) return null;
    const self = this;
    function aug(u, seen) {
      for (const v of self.neighbors(u)) {
        if (seen[v] || !self.isValidPair(u, v)) continue;
        seen[v] = true;
        if (match[v] === undefined || aug(match[v], seen)) { match[v] = u; return true; }
      }
      return false;
    }
    for (const u of left) if (!aug(u, {})) return null;
    return Object.keys(match).map(v => [match[v], +v]);
  };

  Game.prototype.hint = function () {
    if (this.level.goal.type === 'clear') {
      const sol = this.solveClear();
      return sol && sol.length ? pick(this.rng, sol) : null;
    }
    const m = this.allMoves();
    return m.length ? pick(this.rng, m) : null;
  };

  // Called when the player picks two tiles. `now` is game time in seconds.
  Game.prototype.tryMatch = function (i, j) {
    if (this.status !== 'playing') return { ok: false };
    const rules = this.config.rules || {}, sc = this.config.scoring;
    if (!this.isValidPair(i, j)) {
      if (rules.wrongPairBreaksCombo) { this.combo = 0; this.multiplier = 1; }
      return { ok: false };
    }
    const now = this.elapsed;
    this.combo = (now - this.lastMatchAt <= sc.comboWindowSec) ? this.combo + 1 : 0;
    this.lastMatchAt = now;
    this.multiplier = Math.min(sc.maxMultiplier, 1 + this.combo * sc.multiplierStep);
    const points = Math.round(sc.pointsPerMatch * this.multiplier);
    this.score += points; this.matches++; this.moves++;
    if (this.movesLeft != null) this.movesLeft--;
    this.grid[i] = null; this.grid[j] = null;
    let fresh = [];
    if (this.level.refill) fresh = this._gravity();
    this._checkEnd();
    return { ok: true, points: points, multiplier: this.multiplier, combo: this.combo, removed: [i, j], fresh: fresh };
  };

  Game.prototype._gravity = function () {
    const fresh = [];
    for (let c = 0; c < this.cols; c++) {
      const col = [];
      for (let r = this.rows - 1; r >= 0; r--) { const t = this.grid[this.idx(r, c)]; if (t) col.push(t); }
      for (let r = this.rows - 1, k = 0; r >= 0; r--, k++) {
        const i = this.idx(r, c);
        if (k < col.length) this.grid[i] = col[k];
        else { this.grid[i] = this._tile(pick(this.rng, this.level.pool)); fresh.push(i); }
      }
    }
    this._ensureMoves(fresh);
    return fresh;
  };

  Game.prototype.tick = function (dt) {
    if (this.status !== 'playing') return;
    this.elapsed += dt;
    if (this.timeLeft != null) {
      this.timeLeft = Math.max(0, this.timeLeft - dt);
      if (this.timeLeft === 0) this._lose('time');
    }
  };

  Game.prototype.goalProgress = function () {
    const g = this.level.goal;
    if (g.type === 'clear') { const left = this.grid.filter(Boolean).length; return { current: this.grid.length - left, total: this.grid.length }; }
    if (g.type === 'matches') return { current: this.matches, total: g.value };
    return { current: this.score, total: g.value };
  };

  Game.prototype._checkEnd = function () {
    const p = this.goalProgress();
    if (p.current >= p.total) {
      this.status = 'won';
      const tb = this.config.scoring.timeBonusPerSecond || 0;
      if (tb && this.timeLeft) this.score += Math.round(tb * this.timeLeft);
      return;
    }
    if (this.movesLeft === 0) return this._lose('moves');
    if (this.level.goal.type === 'clear' && !this.solveClear()) return this._lose('stuck');
  };
  Game.prototype._lose = function (why) { this.status = 'lost'; this.lostReason = why; };

  // Shuffle the remaining tiles (used when a refill board runs dry; also a future booster).
  Game.prototype.shuffle = function () {
    const idx = [], vals = [];
    this.grid.forEach((t, i) => { if (t) { idx.push(i); vals.push(t); } });
    for (let k = vals.length - 1; k > 0; k--) { const m = Math.floor(this.rng() * (k + 1)); [vals[k], vals[m]] = [vals[m], vals[k]]; }
    idx.forEach((i, k) => { this.grid[i] = vals[k]; });
    if (this.level.refill) this._ensureMoves(idx);
  };

  const api = { Game: Game, OPERATIONS: OPERATIONS, resolveLevel: resolveLevel, makeRng: makeRng };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Sum10 = api;
})(typeof window !== 'undefined' ? window : globalThis);
