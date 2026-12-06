/*
 * Builds levels.json: the level table below + global economy/scoring settings,
 * then auto-balances goal numbers with a simulated "average player".
 * Run: node tools/build-levels.js   (from the sum10 folder)
 * Edit the TABLE or the SETTINGS and re-run; or edit levels.json by hand.
 */
const fs = require('fs');
const path = require('path');
const { Game } = require('../engine.js');

const SETTINGS = {
  version: 1,
  economy: {
    currency: 'coins',
    welcomeBonusCoins: 50,      // given once after username setup
    hintCostCoins: 10,
    levelCompleteCoins: 5,      // default reward, a level can override with rewardCoins
    rewardOnReplay: false,      // replays give no coins (prevents farming)
    unlockLevelCoins: 50,       // pay to open the next locked level without finishing the current one
  },
  scoring: {
    pointsPerMatch: 10,
    comboWindowSec: 3,          // next match within this many seconds keeps the combo
    multiplierStep: 1,          // each combo step adds +1x
    maxMultiplier: 5,
    timeBonusPerSecond: 0,      // optional bonus for seconds left on a timed win
  },
  rules: {
    adjacency: 'orthogonal',    // 'orthogonal' (4 neighbours) or 'eight' (with diagonals)
    minMovesOnBoard: 1,         // refill boards always keep at least this many valid pairs
    wrongPairBreaksCombo: true,
  },
  levelDefaults: { operation: 'sum', timeLimitSec: null, moveLimit: null },
  monetization: {
    removeAdsProductId: 'com.sum10game.app.removeads',  // non-consumable in App Store Connect
    removeAdsPriceFallback: '$1.99',  // shown only if the App Store price can't be loaded
    parentalGate: true,               // ask a grown-up before any purchase (kid-friendly)
    ads: {
      enabled: true,
      firstInterstitialAfterLevel: 5, // no ads while players learn the game
      interstitialEveryNWins: 3,
      minSecondsBetweenInterstitials: 120,
      rewardedAdCoins: 20,            // "Watch an ad for coins"
      childDirected: true,            // ad network setting: treat as child-directed, no personalised ads
      maxAdContentRating: 'G',
      bannerOnMap: true,              // small banner at the bottom of the level map only, never during play
      admob: {
        // The App ID also goes in ios/project.yml (Info.plist GADApplicationIdentifier).
        appId: 'ca-app-pub-4305960980919030~4343138798',
        bannerUnitId: 'ca-app-pub-4305960980919030/6829701338',
        interstitialUnitId: 'ca-app-pub-4305960980919030/9669945108',  // real Sum10 interstitial unit
        rewardedUnitId: 'ca-app-pub-4305960980919030/2992856115',      // real Sum10 rewarded unit
        useTestAdsInDebug: true,      // debug builds always show Google test ads (never click your own live ads)
      },
    },
  },
  feedback: { haptics: true },
  // Map chapters: each starts at a level and paints the path with its own theme.
  // themes: meadow, beach, candy, sunset, space, snow, reef, jungle, volcano, rainbow
  chapters: [
    { name: 'Sunny Meadow', firstLevel: 1, theme: 'meadow' },
    { name: 'Beach Bay', firstLevel: 11, theme: 'beach' },
    { name: 'Candy Hills', firstLevel: 21, theme: 'candy' },
    { name: 'Sunset Dunes', firstLevel: 31, theme: 'sunset' },
    { name: 'Starry Sky', firstLevel: 41, theme: 'space' },
    { name: 'Frosty Peaks', firstLevel: 51, theme: 'snow' },
    { name: 'Coral Reef', firstLevel: 61, theme: 'reef' },
    { name: 'Jungle Falls', firstLevel: 71, theme: 'jungle' },
    { name: 'Volcano Island', firstLevel: 81, theme: 'volcano' },
    { name: 'Rainbow Castle', firstLevel: 91, theme: 'rainbow' },
  ],
  // First-time tips. Shown once each. {target}, {example}, {hintCost}, {unlockCost} are filled in automatically.
  // trigger: mapOpen | levelStart | firstMatch. anchor: which part of the screen the arrow points at.
  tutorial: {
    tips: [
      { id: 'map-current', trigger: 'mapOpen', anchor: 'currentLevel', text: 'This is your level. Tap it to play.' },
      { id: 'pair-demo', trigger: 'levelStart', when: { level: 1 }, anchor: 'board', demo: 'pair', text: 'Tap two neighbours that make {target}.' },
      { id: 'combo', trigger: 'firstMatch', anchor: 'combo', text: 'Make the next pair quickly to build a combo.' },
      { id: 'hint', trigger: 'levelStart', when: { minLevel: 2 }, anchor: 'hint', text: 'Stuck? A hint shows a pair for {hintCost} coins. Tapping it again is free.' },
      { id: 'timer', trigger: 'levelStart', when: { timed: true }, anchor: 'limit', text: 'Beat the clock. Reach the goal before time runs out.' },
      { id: 'score', trigger: 'levelStart', when: { goal: 'score' }, anchor: 'goal', text: 'Reach this score to win. Combos help a lot.' },
      { id: 'moves', trigger: 'levelStart', when: { moveLimit: true }, anchor: 'limit', text: 'You only have this many moves.' },
      { id: 'op-difference', trigger: 'levelStart', when: { operation: 'difference' }, anchor: 'goal', text: 'New rule: subtract! Find two neighbours that are {target} apart, like {example}.' },
      { id: 'op-product', trigger: 'levelStart', when: { operation: 'product' }, anchor: 'goal', text: 'New rule: multiply! Find two neighbours that multiply to {target}, like {example}.' },
      { id: 'clear', trigger: 'levelStart', when: { goal: 'clear', minLevel: 2 }, anchor: 'board', text: 'Clear every tile. Choose pairs so no tile is left alone.' },
      { id: 'help', trigger: 'mapOpen', when: { minLevel: 2 }, anchor: 'help', text: 'Not sure what the icons mean? Tap here to see How to play.' },
      { id: 'unlock', trigger: 'mapOpen', when: { minLevel: 3 }, anchor: 'nextLocked', text: 'Stuck? Open the next level for {unlockCost} coins.' },
    ],
  },
};

// id: [rows, cols, target, goal, goalValue (null = auto-balance), timeLimitSec, moveLimit, extra]
const T = [
  [2, 2, 3,  'clear'],
  [2, 4, 4,  'clear'],
  [3, 3, 5,  'matches', 25, 180],
  [3, 4, 5,  'score',   null, null, 12],
  [4, 4, 6,  'clear'],
  [4, 4, 6,  'matches', 10],
  [4, 4, 7,  'score',   null, null, 15],
  [4, 4, 7,  'matches', null, 90],
  [4, 5, 8,  'clear'],
  [4, 5, 8,  'score',   null, 120, null, { rewardCoins: 15, milestone: true }],
  [5, 5, 9,  'matches', 12],
  [5, 5, 9,  'score',   null, null, 18],
  [4, 6, 10, 'clear'],
  [5, 5, 10, 'matches', 15],
  [5, 5, 10, 'score',   null, 120],
  [5, 5, 10, 'matches', null, 90],
  [5, 6, 10, 'clear'],
  [5, 5, 10, 'score',   null, null, 20],
  [5, 5, 10, 'matches', null, 75],
  [5, 6, 10, 'score',   null, 120, null, { rewardCoins: 15, milestone: true }],
  [6, 6, 10, 'clear'],
  [5, 6, 10, 'matches', 20],
  [5, 6, 10, 'score',   null, 120],
  [6, 6, 10, 'matches', null, 90],
  [6, 6, 10, 'score',   null, null, 22],
  [6, 6, 10, 'clear',   null, 'auto'],
  [6, 6, 10, 'matches', null, 75],
  [6, 6, 10, 'score',   null, 120],
  [6, 6, 10, 'matches', null, 60],
  [6, 6, 10, 'score',   null, 150, null, { rewardCoins: 15, milestone: true }],
  [5, 5, 11, 'matches', 12, null, null, { minTile: 2 }],
  [5, 5, 11, 'score',   null, null, 18, { minTile: 2 }],
  [6, 6, 11, 'clear',   null, null, null, { minTile: 2 }],
  [5, 6, 12, 'matches', 15, null, null, { minTile: 3 }],
  [5, 6, 12, 'score',   null, 120, null, { minTile: 3 }],
  [6, 6, 12, 'clear',   null, 'auto', null, { minTile: 3 }],
  [6, 6, 12, 'matches', null, 75, null, { minTile: 3 }],
  [6, 6, 13, 'score',   null, null, 22, { minTile: 4 }],
  [6, 6, 13, 'matches', null, 75, null, { minTile: 4 }],
  [6, 7, 13, 'score',   null, 150, null, { minTile: 4, rewardCoins: 15, milestone: true }],
  [6, 7, 14, 'clear',   null, null, null, { minTile: 5 }],
  [6, 7, 14, 'matches', 22, null, null, { minTile: 5 }],
  [6, 7, 14, 'score',   null, 120, null, { minTile: 5 }],
  [7, 7, 15, 'matches', 20, null, null, { minTile: 6 }],
  [7, 7, 15, 'score',   null, 150, null, { minTile: 6 }],
  [8, 6, 12, 'clear',   null, 'auto', null, { minTile: 3 }],
  [7, 7, 10, 'matches', null, 75],
  [7, 7, 10, 'score',   null, null, 25],
  [7, 7, 13, 'matches', null, 75, null, { minTile: 4 }],
  [7, 7, 10, 'score',   null, 180, null, { rewardCoins: 25, milestone: true }],

  // ----- v1.1: levels 51-100, harder, with new rules -----
  // Chapter 6, Frosty Peaks: SUBTRACT. Two neighbours whose difference is the target.
  [5, 6, 3,  'matches', null, 90,   null, { operation: 'difference' }],
  [5, 6, 3,  'clear',   null, null, null, { operation: 'difference' }],
  [5, 5, 4,  'score',   null, null, 18,   { operation: 'difference' }],
  [6, 6, 4,  'matches', null, 90,   null, { operation: 'difference' }],
  [6, 6, 5,  'clear',   null, 'auto', null, { operation: 'difference' }],
  [6, 6, 5,  'score',   null, 120,  null, { operation: 'difference' }],
  [6, 6, 6,  'matches', null, 75,   null, { operation: 'difference', maxTile: 12 }],
  [6, 6, 6,  'score',   null, null, 20,   { operation: 'difference', maxTile: 12 }],
  [6, 7, 7,  'clear',   null, 'auto', null, { operation: 'difference', maxTile: 12 }],
  [6, 7, 7,  'score',   null, 120,  null, { operation: 'difference', maxTile: 12, rewardCoins: 20, milestone: true }],
  // Chapter 7, Coral Reef: BIG SUMS (15-20) with many different tile values to search.
  [6, 6, 15, 'matches', null, 90,   null, { minTile: 2 }],
  [6, 6, 16, 'score',   null, null, 20,   { minTile: 2 }],
  [6, 7, 16, 'clear',   null, 'auto', null, { minTile: 3 }],
  [7, 7, 17, 'matches', null, 75,   null, { minTile: 2 }],
  [7, 7, 17, 'score',   null, 90,   null, { minTile: 3 }],
  [6, 8, 18, 'clear',   null, 'auto', null, { minTile: 2 }],
  [7, 7, 18, 'matches', null, 60,   null, { minTile: 3 }],
  [7, 7, 19, 'score',   null, null, 20,   { minTile: 2 }],
  [7, 8, 20, 'clear',   null, 'auto', null, { minTile: 3 }],
  [7, 8, 20, 'score',   null, 120,  null, { minTile: 2, rewardCoins: 20, milestone: true }],
  // Chapter 8, Jungle Falls: MULTIPLY. No 1s, so "1 x target" never helps.
  [6, 6, 24, 'matches', 26,   90,   null, { operation: 'product', minTile: 2 }],  // intro: fixed, gentler goal
  [5, 6, 12, 'clear',   null, null, null, { operation: 'product', minTile: 2 }],
  [6, 6, 18, 'score',   null, null, 18,   { operation: 'product', minTile: 2 }],
  [6, 6, 18, 'matches', null, 90,   null, { operation: 'product', minTile: 2 }],
  [6, 6, 24, 'clear',   null, 'auto', null, { operation: 'product', minTile: 2 }],
  [6, 6, 24, 'score',   null, 120,  null, { operation: 'product', minTile: 2 }],
  [6, 7, 30, 'matches', null, 75,   null, { operation: 'product', minTile: 2 }],
  [6, 7, 36, 'score',   null, null, 20,   { operation: 'product', minTile: 2 }],
  [6, 8, 48, 'clear',   null, 'auto', null, { operation: 'product', minTile: 2 }],
  [7, 7, 60, 'score',   null, 120,  null, { operation: 'product', minTile: 2, rewardCoins: 20, milestone: true }],
  // Chapter 9, Volcano Island: MIXED rules, bigger boards, tighter limits.
  [7, 7, 9,  'matches', null, 60,   null, { operation: 'difference', maxTile: 18 }],
  [7, 7, 21, 'score',   null, null, 22,   { minTile: 3 }],
  [6, 8, 36, 'clear',   null, 'auto', null, { operation: 'product', minTile: 2 }],
  [7, 8, 8,  'score',   null, 90,   null, { operation: 'difference', maxTile: 16 }],
  [8, 8, 22, 'clear',   null, 'auto', null, { minTile: 3 }],
  [7, 8, 40, 'matches', null, 75,   null, { operation: 'product', minTile: 2 }],
  [8, 8, 10, 'score',   null, null, 24,   { operation: 'difference', maxTile: 20 }],
  [8, 8, 24, 'matches', null, 60,   null, { minTile: 2 }],
  [8, 8, 72, 'clear',   null, 'auto', null, { operation: 'product', minTile: 2 }],
  [8, 8, 25, 'score',   null, 120,  null, { minTile: 3, rewardCoins: 25, milestone: true }],
  // Chapter 10, Rainbow Castle: the hardest mix. Level 100 is the final challenge: a big score on the clock.
  [8, 8, 11, 'matches', null, 60,   null, { operation: 'difference', maxTile: 20 }],
  [8, 8, 48, 'score',   null, 90,   null, { operation: 'product', minTile: 2 }],
  [8, 8, 26, 'clear',   null, 'auto', null, { minTile: 2 }],
  [8, 8, 12, 'score',   null, null, 22,   { operation: 'difference', maxTile: 24 }],
  [8, 8, 60, 'clear',   null, 'auto', null, { operation: 'product', minTile: 2 }],
  [8, 8, 27, 'matches', null, 60,   null, { minTile: 2 }],
  [8, 8, 13, 'clear',   null, 'auto', null, { operation: 'difference', maxTile: 25 }],
  [8, 8, 84, 'score',   null, null, 24,   { operation: 'product', minTile: 2 }],
  [8, 8, 28, 'score',   null, 90,   null, { minTile: 2 }],
  [8, 8, 30, 'score',   null, 120,  null, { minTile: 2, rewardCoins: 50, milestone: true }],
];

// ---------- Simulated player ----------
// Seconds per move: reaction time plus search time. Search grows with board size and
// shrinks when many valid pairs are visible. Mean is ~2.5s on 3x3 and ~3.3s on 5x5.
// This is a GUESS until real playtests; tune SEARCH_FACTOR after watching people play.
// Two player models. Levels 1-50 use the average player. Levels 51-100 are only reached by players
// who beat level 50 (a tester's nephew did that in about an hour), so they are balanced against a
// faster, more careful "skilled" player.
const PLAYERS = {
  average: { reaction: 0.8, search: 0.25, safeClear: 0.85 },
  skilled: { reaction: 0.55, search: 0.14, safeClear: 0.95 },
};
const playerFor = id => (id <= 50 ? PLAYERS.average : PLAYERS.skilled);
function moveTime(rng, g, P) {
  const cells = g.grid.filter(Boolean).length;
  const visible = Math.max(1, g.allMoves().length);
  const mean = P.search * cells / Math.sqrt(visible);
  return P.reaction + mean * -Math.log(1 - rng() * 0.98);
}

function simulate(config, id, seed) {
  const g = new Game(config, id, seed);
  const rng = g.rng;
  const L = g.level;
  const P = playerFor(id);
  let guard = 0;
  while (g.status === 'playing' && guard++ < 5000) {
    g.tick(moveTime(rng, g, P));
    if (g.status !== 'playing') break;
    let mv;
    if (L.goal.type === 'clear') {
      const sol = g.solveClear();
      // a decent player usually sees a "safe" pair, sometimes grabs any pair
      mv = (sol && rng() < P.safeClear) ? sol[Math.floor(rng() * sol.length)] : (g.allMoves()[0] || sol && sol[0]);
    } else {
      const all = g.allMoves();
      mv = all[Math.floor(rng() * all.length)];
    }
    if (!mv) { g.shuffle(); continue; }
    g.tryMatch(mv[0], mv[1]);
  }
  return g;
}

function percentile(arr, p) {
  const s = arr.slice().sort((a, b) => a - b);
  return s[Math.min(s.length - 1, Math.floor(p * s.length))];
}

const RUNS = 400;
const levels = T.map((row, k) => {
  const [rows, cols, target, type, value, time, moves, extra] = row;
  const lvl = { id: k + 1, rows, cols, target, goal: { type } };
  if (value != null) lvl.goal.value = value;
  if (time && time !== 'auto') lvl.timeLimitSec = time;
  if (time === 'auto') lvl.timeLimitSec = 'auto';
  if (moves) lvl.moveLimit = moves;
  return Object.assign(lvl, extra || {});
});

const config = Object.assign({}, SETTINGS, { levels });
// How hard the auto-balanced goals are: share of simulated players who would FAIL.
// Levels 1-50 rise from 10% to 50% (unchanged since 1.0). Levels 51-100 are for players who
// beat all of those, so they start at 45% and climb to 75%. The simulated player picks pairs
// at random, so real players who plan ahead do much better than these numbers.
const failRate = id => id <= 50 ? 0.10 + 0.40 * (id - 1) / 49 : 0.45 + 0.30 * (id - 51) / 49;

const report = [];
for (const lvl of levels) {
  const needsValue = lvl.goal.type !== 'clear' && lvl.goal.value == null;
  const needsTime = lvl.timeLimitSec === 'auto';
  if (needsValue || needsTime) {
    const probe = JSON.parse(JSON.stringify(config));
    const pl = probe.levels.find(l => l.id === lvl.id);
    pl.goal.value = 1e9; if (needsTime) pl.timeLimitSec = null;
    const results = [];
    for (let s = 1; s <= RUNS; s++) {
      if (needsTime) {
        // time to clear: run until the board is clear (or stuck)
        const g = simulate(probe, lvl.id, s * 7919);
        if (g.status === 'won') results.push(g.elapsed);
      } else {
        const g = simulate(probe, lvl.id, s * 7919);
        results.push(lvl.goal.type === 'score' ? g.score : g.matches);
      }
    }
    if (needsTime) {
      const t = percentile(results, 1 - failRate(lvl.id));
      // Levels 1-50 get 15% slack, rounded up to 10s. Harder levels get no slack, rounded up to 5s.
      // Floor for harder levels: at least 1.5s per pair, so a real person always has time to tap.
      const floor = 1.5 * (lvl.rows * lvl.cols) / 2;
      lvl.timeLimitSec = lvl.id <= 50 ? Math.ceil(t * 1.15 / 10) * 10 : Math.ceil(Math.max(t, floor) / 5) * 5;
    } else {
      const v = percentile(results, failRate(lvl.id));
      const step = lvl.goal.type === 'score' ? (v >= 1000 ? 50 : 10) : (v >= 20 ? 5 : 1);
      lvl.goal.value = Math.max(step, Math.floor(v / step) * step);
    }
  }
}
// verify pass rate of the final table
for (const lvl of levels) {
  let wins = 0;
  for (let s = 1; s <= RUNS; s++) if (simulate(config, lvl.id, s * 104729).status === 'won') wins++;
  lvl._simPassRate = Math.round(100 * wins / RUNS);
  report.push(`L${String(lvl.id).padStart(3)} ${lvl.rows}x${lvl.cols} ${lvl.target} ${lvl.goal.type.padEnd(7)} ${String(lvl.goal.value ?? '').padStart(5)} t=${lvl.timeLimitSec ?? '-'} m=${lvl.moveLimit ?? '-'}  pass ${lvl._simPassRate}% (${lvl.id <= 50 ? 'average' : 'skilled'} player)`);
}
console.log(report.join('\n'));

const out = Object.assign({}, SETTINGS, {
  levels: levels.map(l => { const c = Object.assign({}, l); delete c._simPassRate; return c; }),
});
fs.writeFileSync(path.join(__dirname, '..', 'levels.json'), JSON.stringify(out, null, 2) + '\n');
fs.writeFileSync(path.join(__dirname, '..', 'balance-report.txt'),
  'Simulated pass rate per level (' + RUNS + ' runs each; levels 1-50 average player, 51-100 skilled player; see tools/build-levels.js)\n\n' + report.join('\n') + '\n');
