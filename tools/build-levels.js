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
        interstitialUnitId: 'ca-app-pub-3940256099942544/4411468910',  // TEST unit, replace with the real one
        rewardedUnitId: 'ca-app-pub-3940256099942544/1712485313',      // TEST unit, replace with the real one
        useTestAdsInDebug: true,      // debug builds always show Google test ads (never click your own live ads)
      },
    },
  },
  feedback: { haptics: true },
  // Map chapters: each starts at a level and paints the path with its own theme.
  // themes: meadow, beach, candy, sunset, space
  chapters: [
    { name: 'Sunny Meadow', firstLevel: 1, theme: 'meadow' },
    { name: 'Beach Bay', firstLevel: 11, theme: 'beach' },
    { name: 'Candy Hills', firstLevel: 21, theme: 'candy' },
    { name: 'Sunset Dunes', firstLevel: 31, theme: 'sunset' },
    { name: 'Starry Sky', firstLevel: 41, theme: 'space' },
  ],
  // First-time tips. Shown once each. {target}, {hintCost}, {unlockCost} are filled in automatically.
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
];

// ---------- Simulated player ----------
// Seconds per move: reaction time plus search time. Search grows with board size and
// shrinks when many valid pairs are visible. Mean is ~2.5s on 3x3 and ~3.3s on 5x5.
// This is a GUESS until real playtests; tune SEARCH_FACTOR after watching people play.
const REACTION = 0.8, SEARCH_FACTOR = 0.25;
function moveTime(rng, g) {
  const cells = g.grid.filter(Boolean).length;
  const visible = Math.max(1, g.allMoves().length);
  const mean = SEARCH_FACTOR * cells / Math.sqrt(visible);
  return REACTION + mean * -Math.log(1 - rng() * 0.98);
}

function simulate(config, id, seed) {
  const g = new Game(config, id, seed);
  const rng = g.rng;
  const L = g.level;
  let guard = 0;
  while (g.status === 'playing' && guard++ < 5000) {
    g.tick(moveTime(rng, g));
    if (g.status !== 'playing') break;
    let mv;
    if (L.goal.type === 'clear') {
      const sol = g.solveClear();
      // a decent player usually sees a "safe" pair, sometimes grabs any pair
      mv = (sol && rng() < 0.85) ? sol[Math.floor(rng() * sol.length)] : (g.allMoves()[0] || sol && sol[0]);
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
// How hard the auto-balanced goals are: share of simulated players who would FAIL. Rises over 50 levels.
const failRate = id => 0.10 + 0.40 * (id - 1) / 49;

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
      lvl.timeLimitSec = Math.ceil(t * 1.15 / 10) * 10;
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
  report.push(`L${String(lvl.id).padStart(2)} ${lvl.rows}x${lvl.cols} ${lvl.target} ${lvl.goal.type.padEnd(7)} ${String(lvl.goal.value ?? '').padStart(5)} t=${lvl.timeLimitSec ?? '-'} m=${lvl.moveLimit ?? '-'}  pass ${lvl._simPassRate}%`);
}
console.log(report.join('\n'));

const out = Object.assign({}, SETTINGS, {
  levels: levels.map(l => { const c = Object.assign({}, l); delete c._simPassRate; return c; }),
});
fs.writeFileSync(path.join(__dirname, '..', 'levels.json'), JSON.stringify(out, null, 2) + '\n');
fs.writeFileSync(path.join(__dirname, '..', 'balance-report.txt'),
  'Simulated pass rate per level (' + RUNS + ' runs each, average-player model, see tools/build-levels.js)\n\n' + report.join('\n') + '\n');
