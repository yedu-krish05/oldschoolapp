const test = require("node:test");
const assert = require("node:assert/strict");
const {
  createInitialGameState,
  applyTicTacToeMove,
  applySosMove,
  applyDotsMove,
  applyHangmanGuess,
  validateBattleshipFleet,
  applyBattleshipShot,
  computeNpatScores,
} = require("../lib/gameValidators");

test("Tic-Tac-Toe enforces turn order and detects win", () => {
  let { state } = createInitialGameState("tic_tac_toe", ["u1", "u2"]);
  assert.throws(() => applyTicTacToeMove(state, 1, 0), /Not your turn/);
  state = applyTicTacToeMove(state, 0, 0).nextState;
  state = applyTicTacToeMove(state, 1, 3).nextState;
  state = applyTicTacToeMove(state, 0, 1).nextState;
  state = applyTicTacToeMove(state, 1, 4).nextState;
  const res = applyTicTacToeMove(state, 0, 2);
  assert.equal(res.finished, true);
  assert.equal(res.winnerIndex, 0);
});

test("SOS awards extra turn and points", () => {
  let { state } = createInitialGameState("sos", ["u1", "u2"], { gridSize: 3 });
  state = applySosMove(state, 0, { index: 0, letter: "S" }).nextState;
  state = applySosMove(state, 1, { index: 2, letter: "S" }).nextState;
  const res = applySosMove(state, 0, { index: 1, letter: "O" });
  assert.deepEqual(res.nextState.scores, [1, 0]);
  assert.equal(res.nextState.currentPlayerIndex, 0);
});

test("Dots & Boxes closes box and grants extra turn", () => {
  let { state } = createInitialGameState("dots_and_boxes", ["u1", "u2"], { gridBoxes: 3 });
  state = applyDotsMove(state, 0, { isHorizontal: true, row: 0, col: 0 }).nextState;
  state = applyDotsMove(state, 1, { isHorizontal: true, row: 1, col: 0 }).nextState;
  state = applyDotsMove(state, 0, { isHorizontal: false, row: 0, col: 0 }).nextState;
  const res = applyDotsMove(state, 1, { isHorizontal: false, row: 0, col: 1 });
  assert.deepEqual(res.nextState.scores, [0, 1]);
  assert.equal(res.nextState.currentPlayerIndex, 1);
});

test("Hangman never leaks answer until game finishes", () => {
  let { state, serverSecret } = createInitialGameState("hangman", ["u1", "u2"], { customChallenge: false });
  assert.equal(state.revealedAnswer, null);
  assert.equal(state.wordLength, serverSecret.targetWord.length);
  // Test against a deterministic 3-letter word "INK"
  state.maskedLetters = [null, null, null];
  state.wordLength = 3;
  const res = applyHangmanGuess(state, "INK", "I");
  assert.equal(res.nextState.revealedAnswer, null);
  const res2 = applyHangmanGuess(res.nextState, "INK", "N");
  const res3 = applyHangmanGuess(res2.nextState, "INK", "K");
  assert.equal(res3.isWon, true);
  assert.equal(res3.nextState.revealedAnswer, "INK");
});

test("Battleship validates fleet and detects sunk ship", () => {
  const p1Ships = [
    { id: "battleship", name: "Battleship", cells: [0, 1, 2, 3] },
    { id: "cruiser", name: "Cruiser", cells: [8, 9, 10] },
    { id: "submarine", name: "Submarine", cells: [16, 17, 18] },
    { id: "destroyer", name: "Destroyer", cells: [24, 25] },
  ];
  assert.equal(validateBattleshipFleet(p1Ships, 8), true);
  let { state } = createInitialGameState("battleship", ["u1", "u2"], { boardSize: 8 });
  state.phase = "battle";
  state = applyBattleshipShot(state, ["u1", "u2"], 0, p1Ships, 24).nextState;
  state = applyBattleshipShot(state, ["u1", "u2"], 1, p1Ships, 63).nextState;
  const sunk = applyBattleshipShot(state, ["u1", "u2"], 0, p1Ships, 25);
  assert.equal(sunk.nextState.shotsByPlayer.u1[1].sunkShipName, "Destroyer");
});

test("NPAT scores unique/shared and respects disputes", () => {
  const scores = computeNpatScores(
    ["u1", "u2"],
    {
      u1: { name: "Alice", place: "Athens", animal: "Ant", thing: "Anchor" },
      u2: { name: "Alice", place: "Austin", animal: "", thing: "Apple" },
    },
    ["u2:place"],
    "A"
  );
  assert.equal(scores.u1, 5 + 10 + 10 + 10);
  assert.equal(scores.u2, 5 + 0 + 0 + 10);
});

test("Server validators reject duplicate moves, out-of-turn moves, and invalid ships", () => {
  let { state } = createInitialGameState("tic_tac_toe", ["u1", "u2"]);
  state = applyTicTacToeMove(state, 0, 4).nextState;
  assert.throws(() => applyTicTacToeMove(state, 1, 4), /already occupied/);
  assert.throws(() => applyTicTacToeMove(state, 0, 0), /Not your turn/);

  const overlappingFleet = [
    { id: "battleship", name: "Battleship", cells: [0, 1, 2, 3] },
    { id: "cruiser", name: "Cruiser", cells: [3, 11, 19] },
    { id: "submarine", name: "Submarine", cells: [16, 17, 18] },
    { id: "destroyer", name: "Destroyer", cells: [24, 25] },
  ];
  assert.equal(validateBattleshipFleet(overlappingFleet, 8), false);
});
