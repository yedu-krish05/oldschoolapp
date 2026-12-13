export type GameType =
  | "tic_tac_toe"
  | "sos"
  | "dots_and_boxes"
  | "hangman"
  | "npat"
  | "battleship";

export interface PlacedShip {
  id: string;
  name: string;
  cells: number[];
}

export interface BattleshipShot {
  cell: number;
  hit: boolean;
  sunkShipName?: string | null;
}

const WIN_LINES = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

const HANGMAN_WORDS: Record<string, string[]> = {
  Animals: ["ELEPHANT", "PENGUIN", "GIRAFFE", "DOLPHIN", "KANGAROO", "CHEETAH", "OCTOPUS", "FLAMINGO", "HEDGEHOG", "SQUIRREL"],
  Countries: ["PORTUGAL", "JAPAN", "ARGENTINA", "MOROCCO", "ICELAND", "THAILAND", "CANADA", "AUSTRALIA", "BRAZIL", "NORWAY"],
  Science: ["GRAVITY", "MOLECULE", "TELESCOPE", "ECLIPSE", "ELECTRON", "SPECTRUM", "CATALYST", "PENDULUM", "GALAXY", "CRYSTAL"],
  "Food & Kitchen": ["PANCAKE", "AVOCADO", "CINNAMON", "ESPRESSO", "CROISSANT", "PINEAPPLE", "PRETZEL", "WAFFLE", "PISTACHIO", "LEMONADE"],
  "School & Study": ["NOTEBOOK", "BACKPACK", "GEOMETRY", "LIBRARY", "CALENDAR", "DIAGRAM", "TEXTBOOK", "HOMEWORK", "COMPASS", "DICTIONARY"],
  "Books & Cinema": ["ODYSSEY", "DETECTIVE", "SOUNDTRACK", "CHAPTER", "TREASURE", "PROLOGUE", "ADVENTURE", "MYSTERY", "LANTERN", "CHRONICLE"],
};

const NPAT_ALPHABET = "ABCDEFGHIJKLMNOPRSTUVW";

export function pickRandomNpatLetter(used: string[] = []): string {
  const pool = NPAT_ALPHABET.split("").filter((c) => !used.includes(c));
  const active = pool.length > 0 ? pool : NPAT_ALPHABET.split("");
  return active[Math.floor(Math.random() * active.length)];
}

export function createInitialGameState(
  gameType: GameType,
  playerOrder: string[],
  config: Record<string, unknown> = {}
): { state: Record<string, unknown>; serverSecret?: Record<string, unknown>; initialPhase: string } {
  switch (gameType) {
    case "tic_tac_toe":
      return {
        initialPhase: "playing",
        state: {
          board: Array(9).fill(null),
          currentPlayerIndex: 0,
          winnerIndex: null,
          isDraw: false,
          winningLine: [],
          sessionWins: [0, 0],
          sessionDraws: 0,
        },
      };
    case "sos": {
      const gridSize = Math.min(6, Math.max(3, Number(config.gridSize ?? 4)));
      const extraTurnOnScore = config.extraTurnOnScore !== false;
      return {
        initialPhase: "playing",
        state: {
          gridSize,
          board: Array(gridSize * gridSize).fill(null),
          currentPlayerIndex: 0,
          scores: [0, 0],
          segments: [],
          extraTurnOnScore,
          isGameOver: false,
          winnerIndex: null,
          isDraw: false,
          lastMoveIndex: null,
        },
      };
    }
    case "dots_and_boxes": {
      const gridBoxes = Math.min(5, Math.max(3, Number(config.gridBoxes ?? 4)));
      return {
        initialPhase: "playing",
        state: {
          gridBoxes,
          horizontalEdges: Array((gridBoxes + 1) * gridBoxes).fill(null),
          verticalEdges: Array(gridBoxes * (gridBoxes + 1)).fill(null),
          boxes: Array(gridBoxes * gridBoxes).fill(null),
          currentPlayerIndex: 0,
          scores: [0, 0],
          isGameOver: false,
          winnerIndex: null,
          isDraw: false,
          lastMove: null,
        },
      };
    }
    case "hangman": {
      const category = String(config.category ?? "Animals");
      const customChallenge = Boolean(config.customChallenge ?? true);
      if (customChallenge) {
        return {
          initialPhase: "setup",
          state: {
            category: "Friend Challenge",
            maskedLetters: [],
            wordLength: 0,
            guessedLetters: [],
            wrongGuesses: 0,
            maxWrongGuesses: 6,
            hint: null,
            revealedAnswer: null,
            isWon: false,
            isLost: false,
            challengerUid: playerOrder[0],
            guesserUid: playerOrder[1] ?? playerOrder[0],
          },
        };
      }
      const words = HANGMAN_WORDS[category] ?? HANGMAN_WORDS.Animals;
      const secretWord = words[Math.floor(Math.random() * words.length)];
      return {
        initialPhase: "playing",
        state: {
          category,
          maskedLetters: Array(secretWord.length).fill(null),
          wordLength: secretWord.length,
          guessedLetters: [],
          wrongGuesses: 0,
          maxWrongGuesses: 6,
          hint: null,
          revealedAnswer: null,
          isWon: false,
          isLost: false,
          guesserUid: playerOrder[0],
        },
        serverSecret: {
          targetWord: secretWord,
        },
      };
    }
    case "npat": {
      const totalRounds = Math.min(5, Math.max(1, Number(config.totalRounds ?? 3)));
      const roundSeconds = Math.min(120, Math.max(20, Number(config.roundSeconds ?? 60)));
      const letter = pickRandomNpatLetter([]);
      const totalScores: Record<string, number> = {};
      for (const uid of playerOrder) totalScores[uid] = 0;
      return {
        initialPhase: "playing",
        state: {
          config: {
            totalRounds,
            roundSeconds,
            uniquePoints: 10,
            sharedPoints: 5,
          },
          currentRound: 1,
          currentLetter: letter,
          usedLetters: [letter],
          phase: "answering",
          totalScores,
          submittedPlayers: [],
          currentAnswers: {},
          currentDisputes: [],
          history: [],
          winnerIds: [],
        },
      };
    }
    case "battleship": {
      const boardSize = Number(config.boardSize ?? 8) >= 10 ? 10 : 8;
      return {
        initialPhase: "setup",
        state: {
          boardSize,
          phase: "setup",
          currentPlayerIndex: 0,
          readyPlayers: [],
          shotsByPlayer: {
            [playerOrder[0]]: [],
            ...(playerOrder[1] ? { [playerOrder[1]]: [] } : {}),
          },
          sunkShipsByTarget: {
            [playerOrder[0]]: [],
            ...(playerOrder[1] ? { [playerOrder[1]]: [] } : {}),
          },
          winnerIndex: null,
          lastAnnouncement: "Place your fleet secretly.",
        },
      };
    }
  }
}

export function applyTicTacToeMove(
  state: Record<string, unknown>,
  playerIndex: number,
  cellIndex: number
): { nextState: Record<string, unknown>; finished: boolean; winnerIndex: number | null; isDraw: boolean } {
  const board = [...((state.board as (string | null)[]) ?? Array(9).fill(null))];
  const curIdx = Number(state.currentPlayerIndex ?? 0);
  if (state.winnerIndex != null || state.isDraw) {
    throw new Error("Game is already finished.");
  }
  if (curIdx !== playerIndex) {
    throw new Error("Not your turn.");
  }
  if (!Number.isInteger(cellIndex) || cellIndex < 0 || cellIndex >= 9) {
    throw new Error("Cell out of range.");
  }
  if (board[cellIndex] !== null) {
    throw new Error("Cell already occupied.");
  }

  board[cellIndex] = curIdx === 0 ? "X" : "O";

  for (const line of WIN_LINES) {
    const [a, b, c] = line;
    if (board[a] && board[a] === board[b] && board[b] === board[c]) {
      const sessionWins = [...((state.sessionWins as number[]) ?? [0, 0])];
      sessionWins[curIdx] += 1;
      return {
        finished: true,
        winnerIndex: curIdx,
        isDraw: false,
        nextState: {
          ...state,
          board,
          winnerIndex: curIdx,
          isDraw: false,
          winningLine: line,
          sessionWins,
        },
      };
    }
  }

  const isFull = board.every((c) => c !== null);
  if (isFull) {
    return {
      finished: true,
      winnerIndex: null,
      isDraw: true,
      nextState: {
        ...state,
        board,
        isDraw: true,
        sessionDraws: Number(state.sessionDraws ?? 0) + 1,
      },
    };
  }

  return {
    finished: false,
    winnerIndex: null,
    isDraw: false,
    nextState: {
      ...state,
      board,
      currentPlayerIndex: 1 - curIdx,
    },
  };
}

const SOS_AXES = [
  [0, 1],
  [1, 0],
  [1, 1],
  [1, -1],
];
const SOS_DIRS = [
  [0, 1],
  [0, -1],
  [1, 0],
  [-1, 0],
  [1, 1],
  [-1, -1],
  [1, -1],
  [-1, 1],
];

export function applySosMove(
  state: Record<string, unknown>,
  playerIndex: number,
  move: { index: number; letter: string }
): { nextState: Record<string, unknown>; finished: boolean; winnerIndex: number | null; isDraw: boolean } {
  if (state.isGameOver) throw new Error("Game is already finished.");
  const curIdx = Number(state.currentPlayerIndex ?? 0);
  if (curIdx !== playerIndex) throw new Error("Not your turn.");

  const n = Number(state.gridSize ?? 4);
  const letter = String(move.letter ?? "").toUpperCase();
  const idx = Number(move.index);
  if (letter !== "S" && letter !== "O") throw new Error("Letter must be S or O.");
  const board = [...((state.board as (string | null)[]) ?? Array(n * n).fill(null))];
  if (!Number.isInteger(idx) || idx < 0 || idx >= n * n) {
    throw new Error("Cell out of range.");
  }
  if (board[idx] !== null) throw new Error("Cell already occupied.");

  board[idx] = letter;

  const r = Math.floor(idx / n);
  const c = idx % n;
  const inBounds = (rr: number, cc: number) => rr >= 0 && rr < n && cc >= 0 && cc < n;
  const at = (rr: number, cc: number) => rr * n + cc;

  const newlyFound: { cells: number[]; ownerIndex: number }[] = [];
  if (letter === "O") {
    for (const [dr, dc] of SOS_AXES) {
      const r1 = r - dr;
      const c1 = c - dc;
      const r2 = r + dr;
      const c2 = c + dc;
      if (inBounds(r1, c1) && inBounds(r2, c2)) {
        if (board[at(r1, c1)] === "S" && board[at(r2, c2)] === "S") {
          newlyFound.push({ cells: [at(r1, c1), idx, at(r2, c2)], ownerIndex: curIdx });
        }
      }
    }
  } else {
    for (const [dr, dc] of SOS_DIRS) {
      const r1 = r + dr;
      const c1 = c + dc;
      const r2 = r + dr * 2;
      const c2 = c + dc * 2;
      if (inBounds(r1, c1) && inBounds(r2, c2)) {
        if (board[at(r1, c1)] === "O" && board[at(r2, c2)] === "S") {
          newlyFound.push({ cells: [idx, at(r1, c1), at(r2, c2)], ownerIndex: curIdx });
        }
      }
    }
  }

  const scores = [...((state.scores as number[]) ?? [0, 0])];
  scores[curIdx] += newlyFound.length;
  const segments = [...((state.segments as unknown[]) ?? []), ...newlyFound];
  const full = board.every((x) => x !== null);
  const extraTurnOnScore = state.extraTurnOnScore !== false;

  if (full) {
    const isDraw = scores[0] === scores[1];
    const winnerIndex = isDraw ? null : scores[0] > scores[1] ? 0 : 1;
    return {
      finished: true,
      winnerIndex,
      isDraw,
      nextState: {
        ...state,
        board,
        scores,
        segments,
        isGameOver: true,
        winnerIndex,
        isDraw,
        lastMoveIndex: idx,
      },
    };
  }

  const keepTurn = extraTurnOnScore && newlyFound.length > 0;
  return {
    finished: false,
    winnerIndex: null,
    isDraw: false,
    nextState: {
      ...state,
      board,
      scores,
      segments,
      currentPlayerIndex: keepTurn ? curIdx : 1 - curIdx,
      lastMoveIndex: idx,
    },
  };
}

export function applyDotsMove(
  state: Record<string, unknown>,
  playerIndex: number,
  move: { isHorizontal: boolean; row: number; col: number }
): { nextState: Record<string, unknown>; finished: boolean; winnerIndex: number | null; isDraw: boolean } {
  if (state.isGameOver) throw new Error("Game is already finished.");
  const curIdx = Number(state.currentPlayerIndex ?? 0);
  if (curIdx !== playerIndex) throw new Error("Not your turn.");

  const n = Number(state.gridBoxes ?? 4);
  const isH = Boolean(move.isHorizontal);
  const row = Number(move.row);
  const col = Number(move.col);

  const hEdges = [...(state.horizontalEdges as (number | null)[])];
  const vEdges = [...(state.verticalEdges as (number | null)[])];
  const boxes = [...(state.boxes as (number | null)[])];

  if (isH) {
    if (!Number.isInteger(row) || row < 0 || row > n || !Number.isInteger(col) || col < 0 || col >= n) {
      throw new Error("Horizontal edge out of range.");
    }
    if (hEdges[row * n + col] !== null) throw new Error("Edge already drawn.");
    hEdges[row * n + col] = curIdx;
  } else {
    if (!Number.isInteger(row) || row < 0 || row >= n || !Number.isInteger(col) || col < 0 || col > n) {
      throw new Error("Vertical edge out of range.");
    }
    if (vEdges[row * (n + 1) + col] !== null) throw new Error("Edge already drawn.");
    vEdges[row * (n + 1) + col] = curIdx;
  }

  const isBoxComplete = (br: number, bc: number) =>
    hEdges[br * n + bc] !== null &&
    hEdges[(br + 1) * n + bc] !== null &&
    vEdges[br * (n + 1) + bc] !== null &&
    vEdges[br * (n + 1) + (bc + 1)] !== null;

  const candidates: [number, number][] = [];
  if (isH) {
    if (row > 0) candidates.push([row - 1, col]);
    if (row < n) candidates.push([row, col]);
  } else {
    if (col > 0) candidates.push([row, col - 1]);
    if (col < n) candidates.push([row, col]);
  }

  let claimed = 0;
  for (const [br, bc] of candidates) {
    const bIdx = br * n + bc;
    if (boxes[bIdx] === null && isBoxComplete(br, bc)) {
      boxes[bIdx] = curIdx;
      claimed++;
    }
  }

  const scores = [...((state.scores as number[]) ?? [0, 0])];
  scores[curIdx] += claimed;
  const allClaimed = boxes.every((b) => b !== null);

  if (allClaimed) {
    const isDraw = scores[0] === scores[1];
    const winnerIndex = isDraw ? null : scores[0] > scores[1] ? 0 : 1;
    return {
      finished: true,
      winnerIndex,
      isDraw,
      nextState: {
        ...state,
        horizontalEdges: hEdges,
        verticalEdges: vEdges,
        boxes,
        scores,
        isGameOver: true,
        winnerIndex,
        isDraw,
        lastMove: { isHorizontal: isH, row, col },
      },
    };
  }

  return {
    finished: false,
    winnerIndex: null,
    isDraw: false,
    nextState: {
      ...state,
      horizontalEdges: hEdges,
      verticalEdges: vEdges,
      boxes,
      scores,
      currentPlayerIndex: claimed > 0 ? curIdx : 1 - curIdx,
      lastMove: { isHorizontal: isH, row, col },
    },
  };
}

export function applyHangmanGuess(
  state: Record<string, unknown>,
  secretWord: string,
  letterRaw: string
): { nextState: Record<string, unknown>; finished: boolean; isWon: boolean; isLost: boolean } {
  if (state.isWon || state.isLost) throw new Error("Game is already finished.");
  const letter = String(letterRaw ?? "").trim().toUpperCase();
  if (!/^[A-Z]$/.test(letter)) throw new Error("Guess must be a single A-Z letter.");

  const guessedLetters = [...((state.guessedLetters as string[]) ?? [])];
  if (guessedLetters.includes(letter)) throw new Error("Letter already guessed.");

  guessedLetters.push(letter);
  const masked = [...((state.maskedLetters as (string | null)[]) ?? Array(secretWord.length).fill(null))];
  let hit = false;
  for (let i = 0; i < secretWord.length; i++) {
    if (secretWord[i] === letter) {
      masked[i] = letter;
      hit = true;
    }
  }

  const wrongGuesses = hit ? Number(state.wrongGuesses ?? 0) : Number(state.wrongGuesses ?? 0) + 1;
  const maxWrong = Number(state.maxWrongGuesses ?? 6);
  const isWon = masked.every((c) => c !== null);
  const isLost = !isWon && wrongGuesses >= maxWrong;

  return {
    finished: isWon || isLost,
    isWon,
    isLost,
    nextState: {
      ...state,
      maskedLetters: masked,
      guessedLetters,
      wrongGuesses,
      isWon,
      isLost,
      revealedAnswer: isWon || isLost ? secretWord : null,
    },
  };
}

export function validateBattleshipFleet(ships: PlacedShip[], boardSize: number): boolean {
  const expected = boardSize <= 8 ? [4, 3, 3, 2] : [5, 4, 3, 3, 2];
  if (!Array.isArray(ships) || ships.length !== expected.length) return false;
  const lengths = ships.map((s) => s.cells?.length ?? 0).sort((a, b) => a - b);
  const expSorted = [...expected].sort((a, b) => a - b);
  for (let i = 0; i < lengths.length; i++) {
    if (lengths[i] !== expSorted[i]) return false;
  }

  const occupied = new Set<number>();
  const seenIds = new Set<string>();
  for (const ship of ships) {
    if (!ship.id || seenIds.has(ship.id)) return false;
    seenIds.add(ship.id);
    const coords = ship.cells.map((c) => [Math.floor(c / boardSize), c % boardSize]);
    const sameRow = coords.every((p) => p[0] === coords[0][0]);
    const sameCol = coords.every((p) => p[1] === coords[0][1]);
    if (!sameRow && !sameCol) return false;

    const sorted = (sameRow ? coords.map((p) => p[1]) : coords.map((p) => p[0])).sort((a, b) => a - b);
    for (let i = 1; i < sorted.length; i++) {
      if (sorted[i] !== sorted[i - 1] + 1) return false;
    }

    for (const c of ship.cells) {
      if (!Number.isInteger(c) || c < 0 || c >= boardSize * boardSize) return false;
      if (occupied.has(c)) return false;
      occupied.add(c);
    }
  }
  return true;
}

export function applyBattleshipShot(
  state: Record<string, unknown>,
  playerOrder: string[],
  attackerIdx: number,
  defenderFleet: PlacedShip[],
  targetCell: number
): { nextState: Record<string, unknown>; finished: boolean; winnerIndex: number | null } {
  if (state.phase !== "battle") throw new Error("Not in battle phase.");
  if (Number(state.currentPlayerIndex) !== attackerIdx) throw new Error("Not your turn.");
  const n = Number(state.boardSize ?? 8);
  if (!Number.isInteger(targetCell) || targetCell < 0 || targetCell >= n * n) {
    throw new Error("Target cell out of bounds.");
  }

  const attackerUid = playerOrder[attackerIdx];
  const defenderUid = playerOrder[1 - attackerIdx];

  const shotsByPlayer = { ...(state.shotsByPlayer as Record<string, BattleshipShot[]>) };
  const myShots = [...(shotsByPlayer[attackerUid] ?? [])];
  if (myShots.some((s) => s.cell === targetCell)) {
    throw new Error("Already fired at this coordinate.");
  }

  const hitShip = defenderFleet.find((ship) => ship.cells.includes(targetCell));
  const hitSet = new Set(myShots.filter((s) => s.hit).map((s) => s.cell));
  if (hitShip) hitSet.add(targetCell);

  const sunkShipName = hitShip && hitShip.cells.every((c) => hitSet.has(c)) ? hitShip.name : null;

  myShots.push({
    cell: targetCell,
    hit: Boolean(hitShip),
    sunkShipName,
  });
  shotsByPlayer[attackerUid] = myShots;

  const sunkShipsByTarget = { ...(state.sunkShipsByTarget as Record<string, string[]>) };
  if (sunkShipName) {
    sunkShipsByTarget[defenderUid] = [...(sunkShipsByTarget[defenderUid] ?? []), sunkShipName];
  }

  const allSunk = defenderFleet.every((ship) => ship.cells.every((c) => hitSet.has(c)));
  const lastAnnouncement = allSunk
    ? "Victory! All enemy ships sunk!"
    : sunkShipName
    ? `Direct hit! Sunk enemy ${sunkShipName}!`
    : hitShip
    ? "Hit!"
    : "Splash — Miss.";

  return {
    finished: allSunk,
    winnerIndex: allSunk ? attackerIdx : null,
    nextState: {
      ...state,
      phase: allSunk ? "finished" : "battle",
      currentPlayerIndex: allSunk ? attackerIdx : 1 - attackerIdx,
      shotsByPlayer,
      sunkShipsByTarget,
      winnerIndex: allSunk ? attackerIdx : null,
      lastAnnouncement,
    },
  };
}

export function isBasicNpatValid(answer: string, letter: string): boolean {
  const cleaned = String(answer ?? "").trim();
  if (cleaned.length < 2) return false;
  if (!/^[A-Za-z][A-Za-z\s-]*$/.test(cleaned)) return false;
  return cleaned[0].toUpperCase() === letter.toUpperCase();
}

export function computeNpatScores(
  playerOrder: string[],
  answersByPlayer: Record<string, Record<string, string>>,
  disputedKeys: string[],
  letter: string,
  uniquePoints = 10,
  sharedPoints = 5
): Record<string, number> {
  const scores: Record<string, number> = {};
  for (const uid of playerOrder) scores[uid] = 0;

  for (const cat of ["name", "place", "animal", "thing"]) {
    const validByUid: Record<string, string> = {};
    const freq: Record<string, number> = {};
    for (const uid of playerOrder) {
      const raw = answersByPlayer[uid]?.[cat] ?? "";
      const disputed = disputedKeys.includes(`${uid}:${cat}`);
      if (!disputed && isBasicNpatValid(raw, letter)) {
        const norm = raw.trim().toLowerCase();
        validByUid[uid] = norm;
        freq[norm] = (freq[norm] ?? 0) + 1;
      }
    }
    for (const [uid, norm] of Object.entries(validByUid)) {
      scores[uid] += (freq[norm] ?? 1) > 1 ? sharedPoints : uniquePoints;
    }
  }
  return scores;
}
