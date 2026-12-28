/* ═══════════════════════════════════════════════════════════════
   Lingolex web client — on-device speech studio built on tinyasr
   Engine protocol adapted from tinyasr's reference web page (GPL-3.0-or-later).
   ═══════════════════════════════════════════════════════════════ */
(() => {
  "use strict";

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

  /* ── Constants ───────────────────────────────────────────────── */
  const HF_BASE = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/";
  const LOCAL_MODEL_BASE = new URL("assets/models/", location.href).href;
  const ENGINE_BASE = new URL("assets/engine/", location.href).href;
  const MODEL_BASE = (() => {
    const q = new URLSearchParams(location.search).get("models");
    const u = q || window.LINGOLEX_MODEL_BASE || HF_BASE;
    return String(u).endsWith("/") ? String(u) : String(u) + "/";
  })();
  const LID_AT = [[1, 0.85], [2, 0.75], [5, 0.6], [10, 0.6], [20, 0.6]];
  const LID_MOVE = 0.4;
  const MAX_HISTORY = 24;
  const CODES = { nn: "no-Nynorsk", kmr: "ku-Kurmanji", ckb: "ku-Sorani" };
  // Everyday names people type into the language search that differ from the pack labels.
  const LANG_ALIASES = {
    azeri: "azerbaijani", farsi: "persian", parsi: "persian", mandarin: "chinese",
    castilian: "spanish", holland: "dutch", nederlands: "dutch", bahasa: "indonesian",
    malayalam: "malayalam", "flemish": "dutch",
  };
  const LS = {
    theme: "lingolex.theme",
    selection: "lingolex.selection.v1",
    lastLid: "lingolex.lastLid.v1",
    variants: "lingolex.variant.",
    history: "lingolex.history.v1",
    coi: "lingolex.coi",
  };

  /* ── Small utilities ─────────────────────────────────────────── */
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const base = (t) => String(t || "").split("-")[0].split("_")[0].toLowerCase();
  const store = {
    get(k) { try { return localStorage.getItem(k); } catch { return null; } },
    set(k, v) { try { localStorage.setItem(k, v); } catch { /* private mode / quota */ } },
    del(k) { try { localStorage.removeItem(k); } catch { /* ignore */ } },
  };
  const fmtClock = (sec) => {
    const s = Math.max(0, Math.floor(sec));
    return `${String(Math.floor(s / 60)).padStart(2, "0")}:${String(s % 60).padStart(2, "0")}`;
  };
  const fmtTime = (sec) => {
    if (!isFinite(sec) || sec < 0) sec = 0;
    const m = Math.floor(sec / 60), s = Math.floor(sec % 60);
    return `${m}:${String(s).padStart(2, "0")}`;
  };
  const fmtBytes = (n) => n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.max(0, Math.round(n / 1e3))} KB`;
  const fmtAgo = (ts) => {
    const d = (Date.now() - ts) / 1000;
    if (d < 60) return "just now";
    if (d < 3600) return `${Math.floor(d / 60)} min ago`;
    if (d < 86400) return `${Math.floor(d / 3600)} h ago`;
    return new Date(ts).toLocaleDateString(undefined, { month: "short", day: "numeric" });
  };

  /* ── Element references ──────────────────────────────────────── */
  const el = {
    orbBtn: $("#orbBtn"), orbCanvas: $("#orbCanvas"), orbStage: $("#orbStage"), orbStatus: $("#orbStatus"), recDot: $("#recDot"),
    recordBtn: $("#recordBtn"), uploadBtn: $("#uploadBtn"), fileInput: $("#fileInput"),
    langStatus: $("#langStatus"), langBtn: $("#langBtn"), langTitle: $("#langTitle"), langSub: $("#langSub"),
    lidPanel: $("#lidPanel"), lidHead: $("#lidHead"), lidSpeech: $("#lidSpeech"), lidBars: $("#lidBars"),
    engineLight: $("#engineLight"), engineStatus: $("#engineStatus"), engineThreads: $("#engineThreads"),
    engineProgress: $("#engineProgress"), engineProgressBar: $("#engineProgressBar"),
    langBadge: $("#langBadge"), langBadgeText: $("#langBadge span"), modeBadge: $("#modeBadge"), modeBadgeText: $("#modeBadge span:last-child"), timeMeta: $("#timeMeta"),
    editBtn: $("#editBtn"), copyBtn: $("#copyBtn"), downloadBtn: $("#downloadBtn"), downloadMenu: $("#downloadMenu"),
    saveWavBtn: $("#saveWavBtn"), audioSaveSep: $("#audioSaveSep"), clearBtn: $("#clearBtn"),
    paper: $("#dropzone"), paperCrumb: $("#paperCrumb"), paperWordcount: $("#paperWordcount"),
    transcriptScroll: $("#transcriptScroll"), emptyState: $("#emptyState"), transcript: $("#transcript"),
    playerRow: $("#playerRow"), playerBtn: $("#playerBtn"), player: $("#player"), playerTitle: $("#playerTitle"),
    playerTime: $("#playerTime"), playerFill: $("#playerFill"), playerKnob: $("#playerKnob"), playerTrack: $("#playerTrack"), playerTip: $("#playerTip"),
    statWords: $("#statWords"), statChars: $("#statChars"), statRead: $("#statRead"), footStatusText: $("#footStatusText"),
    historyBtn: $("#historyBtn"), themeBtn: $("#themeBtn"),
    langModal: $("#langModal"), langSearch: $("#langSearch"), autoLangCard: $("#autoLangCard"), langList: $("#langList"), langCount: $("#langCount"),
    historyModal: $("#historyModal"), historyList: $("#historyList"),
    toastStack: $("#toastStack"), srAnnounce: $("#srAnnounce"),
  };
  const scripts = {
    threads: $("#threads-src").textContent,
    worker: $("#worker-src").textContent,
    helper: $("#helper-src").textContent,
    lid: $("#lid-src").textContent,
  };

  /* ── Data loaded from models.json ────────────────────────────── */
  const MODELS = [];
  const MODEL_BY_ID = {};
  let LID_MAP = {};
  let LANG_INDEX = {};
  let LID_NAMES = {};
  const threads = self.crossOriginIsolated && typeof SharedArrayBuffer === "function"
    ? Math.min(4, Math.max(1, navigator.hardwareConcurrency || 1)) : 1;

  function indexModels(meta) {
    MODELS.length = 0;
    LID_MAP = meta.lid || {};
    LANG_INDEX = {};
    for (const m of meta.models || []) {
      MODELS.push(m);
      MODEL_BY_ID[m.id] = m;
      for (const l of m.langs) {
        if (!LANG_INDEX[l.code]) LANG_INDEX[l.code] = { ...l, model: m.id };
        else if (!LANG_INDEX[l.code].native) LANG_INDEX[l.code] = { ...l, model: m.id };
      }
    }
    LID_NAMES = {
      other: "Other / unsure", ca: "Catalan", ne: "Nepali", sw: "Swahili", tl: "Tagalog",
      nn: "Norwegian (Nynorsk)", no: "Norwegian", sr: "Serbian", uz: "Uzbek", zh: "Chinese", ku: "Kurdish",
    };
  }

  function langLabel(code) {
    if (!code) return "Unknown";
    const hit = LANG_INDEX[code];
    if (hit) return hit.label;
    if (LID_NAMES[code]) return LID_NAMES[code];
    const b = base(code);
    if (LANG_INDEX[b]) {
      const variant = code.split("-").slice(1).join(" ");
      return variant ? `${LANG_INDEX[b].label} (${variant})` : LANG_INDEX[b].label;
    }
    try { return new Intl.DisplayNames(["en"], { type: "language" }).of(code) || code; } catch { return code; }
  }
  function langNative(code) {
    const hit = LANG_INDEX[code];
    if (hit && hit.native) return hit.native;
    return "";
  }

  /* ── Persistent preferences & application state ──────────────── */
  function savedLastLid() {
    const l = store.get(LS.lastLid);
    return l && l in LID_MAP ? l : null;
  }
  function saveLastLid(l) { store.set(LS.lastLid, l); }
  function browserLang() {
    const ui = (navigator.language || "en").slice(0, 2).toLowerCase();
    return ui in LID_MAP ? ui : "en";
  }
  function lastLang() { return savedLastLid() || browserLang(); }
  function variantOf(M, l) {
    const v = M.langs.filter((t) => base(t.code) === l);
    const picked = store.get(LS.variants + l);
    return v.find((t) => t.code === picked)?.code || v[0]?.code || l;
  }
  function codeFor(file, l) {
    const M = MODEL_BY_ID[file];
    if (!M) return l;
    const c = CODES[l] || l;
    return M.langs.some((t) => t.code === c) ? c : variantOf(M, base(c));
  }
  function rememberVariant(tag) {
    if (tag && tag.includes("-")) {
      store.set(LS.variants + base(tag), tag);
      store.set(LS.variants + base(tag).replace(/_.*/, ""), tag);
    }
  }
  function loadSelection() {
    try {
      const s = JSON.parse(store.get(LS.selection) || "null");
      if (s && s.mode === "manual" && MODEL_BY_ID[s.file] && MODEL_BY_ID[s.file].langs.some((l) => l.code === s.lang)) return s;
    } catch { /* fall through */ }
    return { mode: "auto" };
  }
  function saveSelection() { store.set(LS.selection, JSON.stringify(S.selection)); }

  const S = {
    selection: { mode: "auto" },
    ready: false,
    bootError: null,
    worker: null, lid: null, lidLangs: null, lidSeq: 0,
    loaded: {}, loading: {},
    currentLang: null,            // language auto-detect is currently listening in
    paras: [[]], paraSrc: [null], paraDur: [0], curPara: 0,
    openW: [], tail: [],
    edited: null,                 // non-null once the user edits the text by hand
    recording: null,              // { rec, stream, ctx, analyser, ... }
    recAudio: [],
    fileMode: false, file: null, mediaUrl: null, mediaName: "",
    busy: false,                  // file transcription running
    starting: false,              // microphone/download start sequence running
    lastRec: null, recTimer: null, finalCheck: null, fileProgress: null,
    historyId: null, historyTimer: null, mediaPara: 0, fileUrl: null,
    follow: true,
    lastLid: null,                // { lang, p, top }
    sourceLang: null,             // language of the current/last result when known
    sourceProb: null,
    lastTitle: "New transcript",
    lastDuration: 0,
    timer: null, recStart: 0,
    editing: false,
    processed: false,             // any audio work happened since load
  };
  S.selection = loadSelection();
  /* ── Asset loading ───────────────────────────────────────────── */
  async function fetchOk(url) {
    const r = await fetch(url);
    if (!r.ok) throw new Error(`${url.split("/").pop()}: ${r.status} ${r.statusText}`);
    return r;
  }
  async function gunzip(buf) {
    const b = new Uint8Array(buf, 0, Math.min(2, buf.byteLength));
    if (b[0] !== 0x1f || b[1] !== 0x8b) return buf;
    if (typeof DecompressionStream === "undefined") throw new Error("This browser cannot unpack gzip-compressed models.");
    return new Response(new Blob([buf]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer();
  }
  const getBinary = (url) => fetchOk(url).then((r) => r.arrayBuffer());
  async function localAsset(name) { return gunzip(await getBinary(LOCAL_MODEL_BASE + name + ".gz")); }
  async function pickWasm(name) {
    const relaxed = await getBinary(ENGINE_BASE + name + "-relaxed.wasm").catch(() => null);
    if (relaxed && WebAssembly.validate(relaxed)) return relaxed;
    return getBinary(ENGINE_BASE + name + ".wasm");
  }
  function engineWorker(kind) {
    const src = URL.createObjectURL(new Blob([scripts.threads, scripts[kind]], { type: "text/javascript" }));
    const w = new Worker(src);
    const release = () => URL.revokeObjectURL(src);
    w.addEventListener("message", release, { once: true });
    w.addEventListener("error", release, { once: true });
    return w;
  }
  const modelUrl = (M) => MODEL_BASE + encodeURIComponent(M.file) + ".gz";

  /* ── Engine boot ─────────────────────────────────────────────── */
  async function boot() {
    const meta = await fetchOk(new URL("models.json", location.href).href).then((r) => r.json());
    indexModels(meta);
    S.selection = loadSelection();
    renderLangList();
    updateLangCard();
    updateLangBadge();
    renderHistory();
    updateStats();
    setOrbState("loading", "Waking up the engine…");
    setEngine("busy", "Waking up the engine…");

    lidBoot().catch((err) => console.warn("tinylid:", err));

    const [wasm, vad, para, mt] = await Promise.all([
      pickWasm("tinyasr"),
      localAsset("silero_vad.onnx"),
      localAsset("tinypar.tpar").catch(() => null),
      threads > 1 ? pickWasm("tinyasr-mt").catch(() => null) : null,
    ]);
    S.worker = engineWorker("worker");
    S.worker.onmessage = onWorker;
    S.worker.onerror = (ev) => {
      ev.preventDefault?.();
      setEngine("error", "The speech engine stopped unexpectedly.");
      setOrbState("error", "Engine error — reload to try again");
      toast("The speech engine stopped unexpectedly. Reload the page to restart it.", "error");
    };
    S.worker.postMessage(
      { type: "init", wasm, vad, para, mt, threads, helper: scripts.helper },
      [wasm, vad].concat(para ? [para] : []).concat(mt ? [mt] : [])
    );
  }

  /* ── Model download with progress ────────────────────────────── */
  function getModel(id) {
    const M = MODEL_BY_ID[id];
    if (!M) return Promise.reject(new Error("Unknown model"));
    const file = M.file;
    if (S.loaded[file]) return Promise.resolve();
    if (S.loading[file]) return S.loading[file].p;
    let done, fail;
    const p = new Promise((res, rej) => { done = res; fail = rej; });
    // Callers attach their own handlers; this keeps an unhandled rejection from firing if none do.
    p.catch(() => {});
    S.loading[file] = { p, done, fail };
    (async () => {
      const label = M.name;
      try {
        progressShow(0, 1);
        setEngine("busy", `Downloading ${label}…`);
        const r = await fetchOk(modelUrl(M));
        const total = +r.headers.get("content-length") || M.size * 1e6;
        const rd = r.body.getReader();
        const parts = [];
        let got = 0;
        for (;;) {
          const { done: end, value } = await rd.read();
          if (end) break;
          parts.push(value);
          got += value.length;
          const frac = clamp(got / total, 0, 1);
          progressShow(frac, 1);
          setEngine("busy", `Downloading ${label} · ${fmtBytes(got)} / ${fmtBytes(total)}`, false);
        }
        setEngine("busy", `Unpacking ${label}…`, false);
        const buf = await gunzip(await new Blob(parts).arrayBuffer());
        setEngine("busy", `Loading ${label} into memory…`, false);
        S.worker.postMessage({ type: "model", file, buf }, [buf]);
      } catch (err) {
        delete S.loading[file];
        progressHide();
        const msg = err?.message || String(err);
        setEngine("error", `Couldn’t load ${label} — ${msg}`);
        setOrbState("error", "Model unavailable");
        footStatus(`Couldn’t load the ${label} model.`);
        fail(new Error(msg));
      }
    })();
    return p;
  }

  /* ── Spoken language ID (tinylid) ────────────────────────────── */
  const lidWait = {};
  async function lidBoot() {
    const [wasm, model, mt] = await Promise.all([
      pickWasm("tinyasr"),
      localAsset("tinylid.bin"),
      threads > 1 ? pickWasm("tinyasr-mt").catch(() => null) : null,
    ]);
    const w = engineWorker("lid");
    S.lid = w;
    w.onmessage = (ev) => {
      const m = ev.data;
      if (m.type === "ready") { S.lidLangs = m.langs; }
      else if (m.type === "probs") { const cb = lidWait[m.id]; delete lidWait[m.id]; cb?.(m.probs); }
      else if (m.type === "error") {
        console.warn("tinylid:", m.text);
        for (const k of Object.keys(lidWait)) { lidWait[k](null); delete lidWait[k]; }
        S.lid = null;
      }
    };
    w.onerror = () => {
      for (const k of Object.keys(lidWait)) { lidWait[k](null); delete lidWait[k]; }
      S.lid = null;
    };
    w.postMessage({ type: "init", wasm, model, mt, threads, helper: scripts.helper }, [wasm, model].concat(mt ? [mt] : []));
  }
  function detect(x) {
    const w = S.lid;
    if (!w || !S.lidLangs) return Promise.resolve(null);
    const id = ++S.lidSeq;
    return new Promise((res) => {
      lidWait[id] = (probs) => {
        if (!probs) return res(null);
        const top = [...probs]
          .map((p, i) => ({ lang: S.lidLangs[i], p }))
          .filter((t) => t.lang !== "other")
          .sort((a, b) => b.p - a.p)
          .slice(0, 5);
        if (!top.length) return res(null);
        res({ lang: top[0].lang, p: top[0].p, top });
      };
      w.postMessage({ type: "predict", id, x }, [x.buffer]);
    });
  }
  // Keep only speech: 30 ms frames louder than the mic's noise floor (+12 dB, at least -55 dBFS), padded 200 ms.
  function speechOnly(a) {
    const hop = 480, nf = Math.floor(a.length / hop);
    if (!nf) return a.subarray(0, 0);
    const db = new Float32Array(nf);
    for (let f = 0; f < nf; f++) {
      let e = 0;
      for (let i = f * hop; i < (f + 1) * hop; i++) e += a[i] * a[i];
      db[f] = 10 * Math.log10(e / hop + 1e-12);
    }
    const floor = [...db].sort((x, y) => x - y)[Math.floor(nf * 0.1)];
    const thr = Math.max(floor + 12, -55), pad = Math.round(0.2 / 0.03);
    const keep = new Uint8Array(nf);
    for (let f = 0; f < nf; f++) if (db[f] > thr) for (let g = Math.max(0, f - pad); g <= Math.min(nf - 1, f + pad); g++) keep[g] = 1;
    const out = new Float32Array(keep.reduce((s, k) => s + k, 0) * hop);
    let o = 0;
    for (let f = 0; f < nf; f++) if (keep[f]) { out.set(a.subarray(f * hop, (f + 1) * hop), o); o += hop; }
    return out;
  }
  async function verdict(x, sec, minP) {
    const sp = speechOnly(x);
    if (sp.length < sec * 16000) return undefined;
    const r = await detect(sp.slice(0, sec * 16000));
    if (r) showLid(r, sec, minP);
    if (r) r.sure = r.p >= minP && r.lang !== "other";
    return r;
  }
  const likeliest = (r) => r.top.find((t) => t.lang in LID_MAP && t.p >= 0.1) || null;
  /* ── Transcript text model ───────────────────────────────────── */
  function wordsToText(words) {
    let out = "";
    for (const w of words) {
      if (w.text === "\n" || w.text === "\n\n") {
        out = out.replace(/[ \t]+$/, "") + w.text;
        continue;
      }
      if (out && !out.endsWith("\n") && !w.join) out += " ";
      out += w.text;
    }
    return out;
  }
  function plainText() {
    if (S.edited !== null) return S.edited.replace(/\s+$/, "");
    return S.paras.map(wordsToText).map((t) => t.replace(/[ \t]+$/, "")).filter((t) => t.trim().length).join("\n\n").replace(/\s+$/, "");
  }
  function hasContent() {
    if (S.edited !== null) return S.edited.trim().length > 0;
    return S.paras.some((p) => p.length > 0) || S.openW.length > 0 || S.tail.length > 0;
  }
  function countStats() {
    const text = plainText();
    const chars = [...text.replace(/\s/g, "")].length;
    let words = 0;
    if (S.edited !== null) {
      words = text.trim() ? text.trim().split(/\s+/).filter(Boolean).length : 0;
    } else {
      for (const p of S.paras) for (const w of p) {
        if (w.text === "\n" || w.text === "\n\n") continue;
        words += w.plain ? w.text.trim().split(/\s+/).filter(Boolean).length : 1;
      }
    }
    return { text, chars, words };
  }
  function updateStats() {
    const { words, chars } = countStats();
    el.statWords.textContent = words.toLocaleString();
    el.statChars.textContent = chars.toLocaleString();
    const sec = words ? Math.max(1, Math.round((words / 200) * 60)) : 0;
    el.statRead.textContent = sec < 60 ? `${sec}s` : `${Math.floor(sec / 60)}m ${sec % 60}s`;
    el.paperWordcount.textContent = `${words.toLocaleString()} ${words === 1 ? "word" : "words"}`;
    updateActionState();
  }
  function updateActionState() {
    const has = hasContent();
    const idle = !S.recording && !S.busy && !S.starting;
    el.copyBtn.disabled = !has;
    el.downloadBtn.disabled = !has;
    el.editBtn.disabled = !(has && (idle || S.editing));
    el.clearBtn.disabled = !(has || S.mediaUrl || S.recAudio.length || S.edited !== null) || S.busy || S.starting;
    const canSaveWav = S.recAudio.length > 0;
    el.saveWavBtn.hidden = !canSaveWav;
    el.audioSaveSep.hidden = !canSaveWav;
    setEditButton();
  }
  function updateEmptyState() {
    const any = S.edited !== null ? S.edited.trim().length > 0 : (S.paras.some((p) => p.length > 0) || S.openW.length > 0 || S.tail.length > 0);
    el.emptyState.hidden = any;
  }
  function scrollToBottom() {
    el.transcriptScroll.scrollTop = el.transcriptScroll.scrollHeight;
  }

  /* ── Rich transcript rendering ───────────────────────────────── */
  let partialBlock = null;
  function makeToken(w, cls, pi, clickable) {
    if (w.plain) {
      const span = document.createElement("span");
      span.className = "w plain";
      span.textContent = w.text;
      return span;
    }
    const span = document.createElement("span");
    span.className = "w" + (cls ? " " + cls : "");
    span.textContent = w.text;
    if (clickable && typeof w.start === "number") {
      span.classList.add("playable");
      span.dataset.t = w.start.toFixed(2);
      span.dataset.p = String(pi);
    }
    return span;
  }
  function appendWords(block, words, { cls = "", pi = null, clickable = false, has = false } = {}) {
    for (const w of words) {
      if (w.text === "\n" || w.text === "\n\n") {
        block.append(document.createTextNode(w.text));
        has = false;
        continue;
      }
      if (has && !w.join) block.append(" ");
      block.append(makeToken(w, cls, pi, clickable));
      has = true;
    }
    return has;
  }
  function renderCommitted() {
    if (S.editing) return;
    el.transcript.textContent = "";
    partialBlock = null;
    if (S.edited !== null) {
      el.transcript.textContent = S.edited;
    } else {
      S.paras.forEach((words, pi) => {
        if (!words || !words.length) return;
        const block = document.createElement("div");
        block.className = "para";
        block.dataset.p = String(pi);
        appendWords(block, words, { pi, clickable: !!S.paraSrc[pi] });
        el.transcript.append(block);
      });
      renderPartial();
      updateEmptyState();
      updateStats();
      if (S.follow) scrollToBottom();
      return;
    }
    updateEmptyState();
    updateStats();
  }
  function renderPartial() {
    if (partialBlock) { partialBlock.remove(); partialBlock = null; }
    if (S.edited !== null || S.editing) { updateEmptyState(); return; }
    const open = S.openW || [], tail = S.tail || [];
    if (!open.length && !tail.length) { updateEmptyState(); if (S.follow) scrollToBottom(); return; }
    const cur = S.paras[S.paras.length - 1] || [];
    const last = cur[cur.length - 1];
    let has = !!last && last.text !== "\n" && last.text !== "\n\n";
    const block = document.createElement("div");
    block.className = "para live";
    has = appendWords(block, open, { cls: "open", has });
    appendWords(block, tail, { cls: "tail", has });
    if (S.recording) {
      const caret = document.createElement("span");
      caret.className = "hint-tail";
      caret.setAttribute("aria-hidden", "true");
      block.append(caret);
    }
    el.transcript.append(block);
    partialBlock = block;
    updateEmptyState();
    if (S.follow) scrollToBottom();
  }

  /* ── Hand-written edits ──────────────────────────────────────── */
  function setEditButton() {
    el.editBtn.classList.toggle("active", S.editing);
    el.editBtn.setAttribute("aria-pressed", S.editing ? "true" : "false");
    const span = el.editBtn.querySelector("span");
    if (span) span.textContent = S.editing ? "Done" : "Edit";
    el.editBtn.title = S.editing ? "Finish editing" : "Edit transcript";
    el.editBtn.setAttribute("aria-label", S.editing ? "Finish editing transcript" : "Edit transcript");
  }
  function enterEdit() {
    if (S.recording || S.busy || S.editing || !hasContent()) return;
    pausePlayer();
    S.editing = true;
    S.edited = plainText().trim();
    if (el.downloadMenu.hidden === false) toggleDownloadMenu(false);
    el.transcript.textContent = S.edited;
    el.transcript.contentEditable = "true";
    el.transcript.spellcheck = "true";
    el.transcript.classList.add("editing");
    el.transcript.focus();
    const range = document.createRange();
    range.selectNodeContents(el.transcript);
    range.collapse(false);
    const sel = window.getSelection();
    sel.removeAllRanges();
    sel.addRange(range);
    updateEmptyState();
    updateStats();
    footStatus("Editing — your changes are kept in this browser when you finish.");
    announce("Editing transcript");
  }
  function exitEdit() {
    if (!S.editing) return;
    S.edited = el.transcript.innerText.replace(/\u00a0/g, " ").replace(/\n{3,}/g, "\n\n").replace(/[ \t]+$/gm, "").replace(/\s+$/, "");
    S.editing = false;
    el.transcript.contentEditable = "false";
    el.transcript.classList.remove("editing");
    el.transcript.textContent = S.edited;
    updateEmptyState();
    updateStats();
    footStatus(S.edited ? "Edits saved." : "Transcript cleared — undo with Ctrl/⌘ Z in the text before leaving edit mode.");
    if (S.edited) scheduleHistorySave(); else removeHistoryEntry(S.historyId);
    announce("Finished editing");
  }
  // Turn a hand-edited text back into paragraphs so a new take can be appended after it.
  function materializeEdited() {
    if (S.edited === null) return;
    const text = S.edited.trim();
    S.edited = null;
    const parts = text ? text.split(/\n{2,}/).map((p) => [{ text: p, start: null, end: null, plain: true }]) : [];
    S.paras = parts.length ? parts : [[]];
    S.paraSrc = S.paras.map(() => null);
    S.paraDur = S.paras.map(() => 0);
    S.curPara = S.paras.length - 1;
    S.openW = []; S.tail = [];
    hidePlayer();
    renderCommitted();
  }
  /* ── Status, toasts, control sync ────────────────────────────── */
  function announce(text) {
    el.srAnnounce.textContent = "";
    setTimeout(() => { el.srAnnounce.textContent = text; }, 40);
  }
  function toast(text, kind = "info", ms = 3600) {
    while (el.toastStack.children.length >= 4) el.toastStack.firstElementChild.remove();
    const t = document.createElement("div");
    t.className = "toast" + (kind === "error" ? " error" : "");
    t.setAttribute("role", kind === "error" ? "alert" : "status");
    const icon = document.createElement("span");
    icon.className = "toast-icon";
    icon.innerHTML = `<svg class="ic" aria-hidden="true"><use href="#i-${kind === "error" ? "close" : "check"}"/></svg>`;
    const txt = document.createElement("span");
    txt.textContent = text;
    t.append(icon, txt);
    el.toastStack.append(t);
    setTimeout(() => {
      t.classList.add("out");
      setTimeout(() => t.remove(), 320);
    }, ms);
    announce(text);
  }
  function footStatus(text) { el.footStatusText.textContent = text; }
  function progressShow(frac, scale = 1) {
    el.engineProgress.hidden = false;
    el.engineProgressBar.style.width = `${clamp(frac / scale, 0, 1) * 100}%`;
  }
  function progressHide() {
    el.engineProgress.hidden = true;
    el.engineProgressBar.style.width = "0%";
  }
  function setEngine(kind, text, updateThreads = true) {
    el.engineLight.className = "engine-light" + (kind && kind !== "idle" ? " " + kind : "");
    el.engineStatus.textContent = text;
    if (updateThreads) el.engineThreads.textContent = S.ready ? (threads > 1 ? `${threads} threads` : "1 thread") : "";
  }
  function setOrbState(state, text) {
    el.orbBtn.dataset.state = state;
    el.orbBtn.disabled = state === "loading";
    if (text !== undefined) el.orbStatus.textContent = text;
    const dot = { recording: "live", loading: "think", processing: "think", idle: S.ready ? "ok" : "", error: "" }[state] || "";
    el.recDot.className = "rec-dot" + (dot ? " " + dot : "");
  }
  function syncControls() {
    const rec = !!S.recording;
    const idle = S.ready && !S.busy && !S.starting;
    el.recordBtn.disabled = !(S.ready && !S.busy && !S.starting);
    el.uploadBtn.disabled = !idle;
    el.orbBtn.disabled = !(S.ready && (rec || idle || S.starting));
    el.langBtn.disabled = !S.ready || S.busy || S.starting;
    el.recordBtn.dataset.recording = rec ? "true" : "false";
    el.recordBtn.querySelector(".btn-record-text").textContent = rec ? "Stop recording" : "Start recording";
    const orbLabel = S.starting ? "Cancel starting the microphone" : rec ? "Stop recording" : "Start recording";
    el.orbBtn.setAttribute("aria-label", orbLabel);
    el.orbBtn.title = S.starting ? "Cancel" : rec ? "Stop recording (Space)" : "Start recording (Space)";
    el.recordBtn.title = rec ? "Stop and keep the transcript (Space)" : "Start recording (Space)";
    el.modeBadge.classList.toggle("live", rec);
    el.modeBadge.classList.toggle("working", !rec && (S.busy || S.starting));
    el.modeBadgeText.textContent = rec ? "Live" : (S.busy || S.starting) ? "Working" : (S.mediaUrl ? "Recorded" : "Ready");
    updateActionState();
  }
  function updateLangBadge() {
    let text = "Waiting for words";
    if (S.recording && S.selection.mode === "auto" && S.currentLang) text = langLabel(S.currentLang);
    else if (S.recording && S.selection.mode === "manual") text = langLabel(S.selection.lang);
    else if (hasContent() && S.sourceLang) {
      text = langLabel(S.sourceLang);
      if (S.selection.mode === "auto" && S.sourceProb != null) text += ` · ${Math.round(S.sourceProb * 100)}%`;
    }
    el.langBadgeText.textContent = text;
  }
  function updateLangCard() {
    if (!MODELS.length) return;
    if (S.selection.mode === "manual") {
      const M = MODEL_BY_ID[S.selection.file];
      const label = langLabel(S.selection.lang), native = langNative(S.selection.lang);
      el.langStatus.textContent = "Chosen by you";
      el.langTitle.textContent = label;
      el.langSub.textContent = `Model: ${M.name}${native && native !== label ? " · " + native : ""}`;
      el.lidPanel.hidden = true;
      return;
    }
    el.langStatus.textContent = "Auto-detect";
    el.langTitle.textContent = "Auto-detect";
    if (S.recording && S.currentLang) {
      el.langSub.textContent = `Listening in ${langLabel(S.currentLang)} — I’ll follow if you switch`;
    } else if (S.lastLid && S.lastLid.top?.length) {
      const known = S.lastLid.lang in LID_MAP;
      el.langSub.textContent = `Last heard: ${langLabel(S.lastLid.lang)} · ${Math.round(S.lastLid.p * 100)}% sure${known ? "" : " (no model yet)"}`;
    } else {
      el.langSub.textContent = "I’ll work out what you’re speaking";
    }
    el.lidPanel.hidden = !(S.lastLid && S.lastLid.top?.length && S.selection.mode === "auto");
  }
  function showLid(r, sec, minP) {
    S.lastLid = { lang: r.lang, p: r.p, top: r.top, sec, minP };
    if (S.selection.mode !== "auto") { updateLangCard(); return; }
    const sure = r.p >= minP && r.lang !== "other";
    el.lidHead.textContent = sure ? `Sounds like ${langLabel(r.lang)}` : "Listening for clues…";
    el.lidSpeech.textContent = `${sec.toFixed(1)}s speech · ${Math.round(r.p * 100)}% sure`;
    el.lidBars.textContent = "";
    r.top.forEach((t, i) => {
      const row = document.createElement("div");
      row.className = "lid-row" + (i === 0 ? " top" : "");
      const name = document.createElement("span");
      name.className = "lid-name";
      name.textContent = t.lang === "other" ? LID_NAMES.other : langLabel(t.lang);
      const track = document.createElement("span");
      track.className = "lid-track";
      const fill = document.createElement("span");
      fill.className = "lid-fill";
      fill.style.width = `${clamp(t.p * 100, 2, 100)}%`;
      track.append(fill);
      const pct = document.createElement("span");
      pct.className = "lid-pct";
      pct.textContent = `${Math.round(t.p * 100)}%`;
      row.append(name, track, pct);
      el.lidBars.append(row);
    });
    el.lidPanel.hidden = false;
    updateLangCard();
  }

  /* ── Recognition engine messages ─────────────────────────────── */
  function handleEvents(m) {
    if (m.reset) {
      const cur = S.paras[S.paras.length - 1];
      cur.length = 0;
      S.openW = [];
      S.tail = [];
    }
    let committed = false, partial = false;
    for (const e of m.ev || []) {
      if (e.type === "commit") {
        S.paras[S.paras.length - 1].push(...e.words);
        S.openW = []; S.tail = [];
        committed = true;
      } else if (e.type === "replace") {
        const cur = S.paras[S.paras.length - 1];
        cur.splice(0, cur.length, ...e.words);
        S.openW = []; S.tail = [];
        committed = true;
      } else if (e.type === "partial") {
        S.openW = e.open || [];
        S.tail = e.tail || [];
        partial = true;
      }
    }
    if (committed || m.reset) renderCommitted();
    else if (partial) { renderPartial(); updateStats(); }
    updateLangBadge();
  }
  function onWorker(ev) {
    const m = ev.data;
    if (m.type === "ready") {
      S.ready = true;
      S.bootError = null;
      progressHide();
      setEngine("ready", "Engine ready — models load on first use");
      setOrbState("idle", "Tap the orb and start talking");
      footStatus("Ready when you are.");
      syncControls();
      updateLangCard();
    } else if (m.type === "loaded") {
      S.loaded[m.file] = true;
      const L = S.loading[m.file];
      if (L) { L.done(); delete S.loading[m.file]; }
      progressHide();
      const M = Object.values(MODEL_BY_ID).find((x) => x.file === m.file);
      const secs = (m.ms / 1000).toFixed(1);
      setEngine("ready", `Loaded “${M?.name || m.file}” in ${secs}s`);
    } else if (m.type === "error") {
      console.error("tinyasr:", m.text);
      progressHide();
      const msg = String(m.text || "Unknown engine error").split("\n")[0];
      for (const key of Object.keys(S.loading)) {
        const L = S.loading[key];
        delete S.loading[key];
        L?.fail(new Error(msg));
      }
      S.busy = false;
      S.starting = false;
      S.fileProgress = null;
      setEngine("error", `Engine error — ${msg}`);
      if (!S.recording) setOrbState("error", "Something went wrong — try again");
      footStatus("The engine hit a snag. Try again.");
      toast(`The speech engine reported: ${msg}`, "error", 5200);
      syncControls();
    } else if (m.type === "events") {
      handleEvents(m);
    } else if (m.type === "progress") {
      S.fileProgress = m.done;
      progressShow(m.done, 1);
      setEngine("busy", `Transcribing… ${Math.round(m.done * 100)}%`, false);
      setOrbState("processing", `Transcribing… ${Math.round(m.done * 100)}%`);
      if (m.lang) S.currentLang = m.lang;
    } else if (m.type === "filedone") {
      onFileDone(m);
    } else if (m.type === "stopped") {
      onStopped();
    } else if (m.type === "finished") {
      onReplayFinished();
    }
  }
  /* ── Recording ───────────────────────────────────────────────── */
  async function toggleRecord() {
    if (S.recording) { stopMic(); return; }
    if (S.starting) { cancelStart(); return; }
    if (!S.ready || S.busy) return;
    await startRecording();
  }
  // Tapping the orb while the browser's permission prompt (or a model fetch) is still pending backs out cleanly.
  function cancelStart() {
    if (!S.starting) return;
    S.startSeq = (S.startSeq || 0) + 1;
    S.starting = false;
    setOrbState("idle", "Tap the orb and start talking");
    setEngine("ready", "Engine ready — models load on first use");
    footStatus("Microphone cancelled. Ready when you are.");
    syncControls();
  }
  function updateRecTimer() {
    if (!S.recording) return;
    el.timeMeta.textContent = fmtClock((performance.now() - S.recStart) / 1000);
  }
  async function startRecording() {
    if (!S.ready || S.recording || S.starting || S.busy) return;
    S.starting = true;
    const seq = (S.startSeq = (S.startSeq || 0) + 1);
    syncControls();
    const auto = S.selection.mode === "auto";
    const startLang = auto ? lastLang() : S.selection.lang;
    const modelId = auto ? LID_MAP[startLang] : S.selection.file;
    const M = MODEL_BY_ID[modelId];
    if (!M) { S.starting = false; syncControls(); return; }
    setOrbState("loading", auto ? "Warming up your voice engine…" : `Warming up ${langLabel(startLang)}…`);
    if (!S.loaded[M.file]) footStatus(`Fetching the ${M.name} model — one time only, then it stays cached.`);
    el.player.pause();
    try {
      try {
        await getModel(modelId);
      } catch (err) {
        if (S.startSeq !== seq) return; // cancelled while loading
        S.starting = false;
        setOrbState("error", "Couldn’t load the language model");
        setEngine("error", `Couldn’t load ${M.name}`);
        footStatus("The model didn’t load. Check your connection and try again.");
        syncControls();
        return;
      }
      if (S.startSeq !== seq) return; // cancelled while the model was loading
      if (S.edited !== null) materializeEdited();
      if (S.paras[S.paras.length - 1].length) {
        S.paras.push([]); S.paraSrc.push(null); S.paraDur.push(0);
      }
      S.curPara = S.paras.length - 1;
      S.recAudio = [];
      S.sourceLang = null; S.sourceProb = null;
      S.currentLang = null; S.lastLid = null; S.lastDuration = 0;
      S.fileMode = false; S.mediaName = "Microphone take"; S.lastTitle = "Microphone take"; S.processed = true;
      S.historyId = null;
      S.follow = true;
      el.paperCrumb.textContent = "Microphone take";
      el.timeMeta.textContent = "00:00";
      S.lastDuration = 0;
      hidePlayer();
      renderCommitted();
      updateLangCard(); updateLangBadge();
      const rec = { lang: startLang, file: M.file, step: 0, busy: false, done: false, para: S.paras[S.paras.length - 1], confirmed: false, p: null, cleared: false };
      S.lastRec = rec;
      let peak = 0, heard = 0, raw = true;
      const onChunk = (x) => {
        if (S.startSeq !== seq) return;
        for (let i = 0; i < x.length; i++) { const a = x[i] < 0 ? -x[i] : x[i]; if (a > peak) peak = a; }
        heard += x.length;
        // Two seconds of digital silence from a "raw" microphone: some setups only deliver sound with browser processing on.
        if (heard >= 2 * 16000 && peak < 0.001 && S.recording?.rec === rec) {
          if (raw) {
            raw = false; heard = 0; peak = 0;
            const old = S.recording;
            closeMic(old);
            openMic(false, onChunk).then((m) => {
              if (S.recording?.rec === rec) Object.assign(S.recording, m); else closeMic(m);
            }).catch((err) => { footStatus("Microphone: " + (err?.message || err)); });
          } else if (heard < 2 * 16000 + x.length) {
            const t = S.recording?.stream?.getAudioTracks?.()[0];
            const st = t?.getSettings?.() || {};
            footStatus(`No sound from “${t?.label || "default microphone"}” — it may be muted, or not the input you speak into.`);
            toast("Your microphone is sending silence. Check that the right input is selected and not muted.", "error", 5200);
          }
        }
        S.recAudio.push(x.slice());
        S.worker.postMessage({ type: "audio", x }, [x.buffer]);
        if (S.selection.mode === "auto") autoStep(rec);
      };
      // If the browser still needs to ask for the microphone, say so — otherwise the prompt can sit ignored behind a spinner.
      let perm = "granted";
      try { perm = (await navigator.permissions?.query({ name: "microphone" }))?.state || "granted"; } catch { /* not supported */ }
      if (S.startSeq !== seq) return;
      if (perm === "prompt") {
        setOrbState("loading", "Allow microphone access in the browser prompt…");
        footStatus("Your browser is asking to use the microphone — choose Allow. Tap the orb to cancel.");
      } else {
        setOrbState("loading", "Opening the microphone…");
      }
      const mic = await openMic(true, onChunk);
      if (S.startSeq !== seq || !S.starting) { closeMic(mic); return; }
      S.worker.postMessage({ type: "start", file: M.file, lang: codeFor(M.file, startLang) });
      S.recording = { ...mic, rec };
      S.starting = false;
      S.currentLang = startLang;
      S.recStart = performance.now();
      clearInterval(S.recTimer);
      S.recTimer = setInterval(updateRecTimer, 250);
      updateRecTimer();
      setOrbState("recording", auto ? `Listening in ${langLabel(startLang)} — speak naturally` : `Listening in ${langLabel(startLang)}`);
      setEngine("ready", `Listening in ${langLabel(startLang)}`);
      footStatus("Recording — pauses are fine, I’ll keep listening.");
      toast("Listening… tap the orb again when you’re done.", "info", 2600);
      updateLangCard(); updateLangBadge(); syncControls();
    } catch (err) {
      if (S.startSeq !== seq) return; // cancelled
      S.starting = false;
      const name = err?.name || "";
      const msg = name === "NotAllowedError" || name === "SecurityError"
        ? "Microphone access was blocked. Allow it in your browser’s site settings, then try again."
        : name === "NotFoundError" || name === "DevicesNotFoundError"
        ? "No microphone was found. Connect one and try again."
        : `Couldn’t start the microphone: ${err?.message || err}`;
      setOrbState("error", "Microphone unavailable");
      if (S.ready) setEngine("ready", "Engine ready — waiting for a microphone");
      footStatus("Microphone unavailable. Upload an audio file instead if you like.");
      toast(msg, "error", 5600);
      syncControls();
    }
  }

  // Auto-detect while speaking: checks at 1, 2, 5, 10 and 20 s, then every 10 s for as long as the take runs,
  // so a long recording that drifts into another language still gets caught. A sure new language switches and replays.
  function autoStep(rec) {
    if (rec.busy || rec.done) return;
    let sec, minP;
    if (rec.step < LID_AT.length) [sec, minP] = LID_AT[rec.step];
    else { sec = 20 + (rec.step - LID_AT.length + 1) * 10; minP = 0.6; }
    const n = S.recAudio.reduce((a, c) => a + c.length, 0);
    if (n < sec * 16000) return;
    rec.busy = true;
    const x = new Float32Array(n);
    let k = 0;
    for (const c of S.recAudio) { x.set(c, k); k += c.length; }
    verdict(x, sec, minP).then((r) => {
      rec.busy = false;
      if (r !== undefined) rec.step++;
      if (!r || !r.sure) return;
      if (!(r.lang in LID_MAP)) {
        rec.unsupported = r.lang;
        if (S.recording?.rec === rec) {
          setOrbState("recording", `Listening in ${langLabel(rec.lang)} — this sounds like ${langLabel(r.lang)}, which has no model yet`);
        }
        return;
      }
      if (r.lang === rec.lang) {
        rec.confirmed = true; rec.p = r.p;
        saveLastLid(r.lang);
        if (S.recording?.rec === rec) {
          S.sourceProb = r.p;
          setOrbState("recording", `Listening in ${langLabel(r.lang)} · ${Math.round(r.p * 100)}% sure — speak naturally`);
          setEngine("ready", `Listening in ${langLabel(r.lang)}`);
          updateLangCard(); updateLangBadge();
        }
        return;
      }
      if (rec.confirmed && r.p < 0.8) return; // a confirmed language only moves on a clearly surer answer
      saveLastLid(r.lang);
      rec.confirmed = true;
      switchTo(rec, r);
    }).catch((err) => { rec.busy = false; console.warn("autoStep:", err); });
  }

  // At Stop: one last tinylid look at all the speech in this take (0.5–30 s), unless a check already confirmed it.
  async function finalCheck(rec) {
    const audio = rec.audio || S.recAudio;
    if (rec.confirmed || !audio.length) return;
    const n = audio.reduce((a, c) => a + c.length, 0);
    const x = new Float32Array(n);
    let k = 0;
    for (const c of audio) { x.set(c, k); k += c.length; }
    const sec = speechOnly(x).length / 16000;
    if (sec < 0.5 || sec > 30) return;
    const r = await verdict(x, sec, 0.6);
    if (!r) return;
    rec.p = r.p;
    if (r.sure) {
      if (!(r.lang in LID_MAP)) { rec.unsupported = r.lang; return; }
      saveLastLid(r.lang);
      if (r.lang !== rec.lang) await switchTo(rec, r);
      return;
    }
    const t = likeliest(r);
    if (t && t.p >= LID_MOVE && t.lang !== rec.lang) await switchTo(rec, t, false);
  }

  // Switch the language of the take in progress (or just finished): load its model, then replay every chunk heard so far.
  async function switchTo(rec, r, sure = true, explicit = null) {
    // explicit: a hand-picked { file } (from the language dialog); otherwise auto-detect picks the model
    const modelId = explicit?.file || LID_MAP[r.lang];
    const M = MODEL_BY_ID[modelId];
    if (!M) return;
    const useLang = explicit?.manual ? r.lang : r.lang;
    const liveNow = S.recording?.rec === rec;
    if (liveNow) {
      setOrbState("recording", `Switching to ${langLabel(useLang)}${S.loaded[M.file] ? "…" : " — fetching model…"}`);
      setEngine(S.loaded[M.file] ? "ready" : "busy", S.loaded[M.file] ? `Switching to ${langLabel(useLang)}…` : `Downloading ${M.name}…`);
    } else if (S.lastRec === rec) {
      setOrbState("processing", `Writing it down in ${langLabel(useLang)}…`);
    }
    try {
      await getModel(modelId);
    } catch (err) {
      if (S.lastRec === rec && !S.recording) { finishStopStatus(rec); }
      return;
    }
    if (rec.cleared) return;
    const live = S.recording?.rec === rec;
    if (!live && S.lastRec !== rec) return; // something newer started meanwhile
    rec.lang = useLang; rec.file = M.file;
    if (!explicit?.manual) rec.p = r.p;
    if (live) {
      S.currentLang = useLang;
      if (!explicit?.manual) S.sourceProb = r.p;
    } else {
      S.sourceLang = useLang; S.sourceProb = explicit?.manual ? null : r.p;
    }
    const audio = rec.audio || S.recAudio;
    S.worker.postMessage({ type: "replay", file: rec.file, lang: codeFor(rec.file, useLang), chunks: audio.map((c) => c.slice()), finish: !live });
    if (live) {
      setOrbState("recording", `Listening in ${langLabel(useLang)}${explicit?.manual ? "" : ` · ${sure ? "detected" : "best guess"}, ${Math.round(r.p * 100)}%`}`);
      setEngine("ready", `Listening in ${langLabel(useLang)}`);
    } else {
      setOrbState("processing", `Writing it down in ${langLabel(useLang)}…`);
      footStatus(`Re-listening to your take in ${langLabel(useLang)}…`);
    }
    updateLangCard(); updateLangBadge();
  }

  // Microphone at the device's own rate (a 16 kHz AudioContext can be silent on 48 kHz hardware), resampled to 16 kHz
  // in a worklet (linear interpolation over a 3-tap average), delivered as 40 ms pieces.
  async function openMic(raw, onChunk) {
    if (!navigator.mediaDevices?.getUserMedia) throw new Error("This browser doesn’t offer microphone capture here. Try https:// or localhost in a recent browser.");
    const stream = await navigator.mediaDevices.getUserMedia({ audio: raw ? { echoCancellation: false, noiseSuppression: false, autoGainControl: false } : true });
    const Ctx = window.AudioContext || window.webkitAudioContext;
    const ctx = new Ctx();
    const proc = `class P extends AudioWorkletProcessor{constructor(){super();this.r=sampleRate/16000;this.t=0;this.p=0;this.q=0;this.o=[]}
process(i){const c=i[0][0];if(!c)return true;const r=this.r,n=c.length,x=new Float32Array(n);
for(let j=0;j<n;j++){const a=j>0?c[j-1]:this.p,b=c[j],d=j+1<n?c[j+1]:c[j];x[j]=r>=2?(a+b+d)/3:b}
let t=this.t;while(t<n-1){const k=Math.floor(t),f=t-k,a=k<0?this.q:x[k];this.o.push(a+(x[k+1]-a)*f);t+=r}
this.t=t-n;this.p=c[n-1];this.q=x[n-1];
if(this.o.length>=640){const o=Float32Array.from(this.o);this.o=[];this.port.postMessage(o,[o.buffer])}return true}}
registerProcessor("p",P)`;
    const url = URL.createObjectURL(new Blob([proc], { type: "text/javascript" }));
    try { await ctx.audioWorklet.addModule(url); } finally { URL.revokeObjectURL(url); }
    const src = ctx.createMediaStreamSource(stream);
    const node = new AudioWorkletNode(ctx, "p");
    const analyser = ctx.createAnalyser();
    analyser.fftSize = 256;
    analyser.smoothingTimeConstant = 0.8;
    src.connect(analyser);
    node.port.onmessage = (ev) => onChunk(ev.data);
    src.connect(node);
    if (ctx.state === "suspended") await ctx.resume();
    return { stream, ctx, analyser };
  }
  function closeMic(m) {
    try { m?.stream?.getTracks?.().forEach((t) => t.stop()); } catch { /* ignore */ }
    try { m?.ctx?.close?.(); } catch { /* ignore */ }
  }
  function stopMic() {
    const r = S.recording;
    if (!r) return;
    S.recording = null;
    if (r.rec) { r.rec.done = true; r.rec.audio = S.recAudio; }
    closeMic(r);
    clearInterval(S.recTimer);
    S.recTimer = null;
    const dur = S.recAudio.reduce((a, c) => a + c.length, 0) / 16000;
    S.lastDuration = dur;
    el.timeMeta.textContent = fmtClock(dur);
    const pi = r.rec ? S.paras.indexOf(r.rec.para) : -1;
    if (S.recAudio.length && pi >= 0) {
      S.paraDur[pi] = dur;
      if (S.paraSrc[pi]?.startsWith("blob:")) URL.revokeObjectURL(S.paraSrc[pi]);
      const url = URL.createObjectURL(wav(S.recAudio));
      S.paraSrc[pi] = url;
      S.mediaUrl = url; S.mediaPara = pi; S.mediaName = "Microphone take";
      loadPlayer(url, pi, `Microphone take · ${fmtTime(dur)}`);
    }
    S.sourceLang = r.rec?.lang || null;
    S.sourceProb = r.rec?.p ?? null;
    setOrbState("idle", "Stopped — polish the words, play them back, or save");
    setEngine("ready", "Finishing your take…");
    footStatus("Stopped. Polishing the last words…");
    S.worker.postMessage({ type: "stop" });
    renderCommitted();
    updateLangBadge(); updateLangCard(); syncControls();
    const rec = r.rec;
    if (S.selection.mode === "auto" && rec && !rec.cleared) {
      S.finalCheck = finalCheck(rec)
        .catch((err) => console.warn("finalCheck:", err))
        .then(() => {
          if (S.lastRec !== rec) return;
          S.finalCheck = null;
          if (S.recording?.rec !== rec) finishStopStatus(rec);
        });
    } else if (rec) {
      finishStopStatus(rec);
    }
    scheduleHistorySave();
    announce("Recording stopped");
  }
  function finishStopStatus(rec) {
    if (!rec || S.lastRec !== rec || S.recording) return;
    S.sourceLang = rec.lang;
    S.sourceProb = rec.p ?? null;
    S.lastDuration = S.lastDuration || S.recAudio.reduce((a, c) => a + c.length, 0) / 16000;
    const { words } = countStats();
    if (words) {
      footStatus(`Done — ${words} ${words === 1 ? "word" : "words"} in ${langLabel(rec.lang)}${rec.p != null ? ` (${Math.round(rec.p * 100)}% sure)` : ""} · ${fmtTime(S.lastDuration)}`);
      setEngine("ready", `Ready · ${langLabel(rec.lang)}`);
      setOrbState("idle", "Done — click any word to replay it from there");
    } else {
      footStatus("No words came through. Try again a little closer to the mic, or upload a recording.");
      setEngine("ready", "Engine ready — models load on first use");
      setOrbState("idle", "Nothing captured — tap the orb to try again");
    }
    updateLangBadge(); updateLangCard(); syncControls();
    scheduleHistorySave();
  }
  function onStopped() {
    if (!S.recording && S.lastRec?.done) {
      renderCommitted();
      if (!S.finalCheck) finishStopStatus(S.lastRec);
    }
    syncControls();
  }
  function onReplayFinished() {
    renderCommitted();
    const rec = S.lastRec;
    if (rec && rec.done) {
      S.sourceLang = rec.lang; S.sourceProb = rec.p ?? null;
      finishStopStatus(rec);
    }
  }

  // The take as a 16 kHz mono 16-bit WAV: exactly the audio the model heard.
  function wav(chunks) {
    const n = chunks.reduce((a, c) => a + c.length, 0);
    const b = new DataView(new ArrayBuffer(44 + 2 * n));
    const str = (o, t) => [...t].forEach((ch, i) => b.setUint8(o + i, ch.charCodeAt(0)));
    str(0, "RIFF"); b.setUint32(4, 36 + 2 * n, true); str(8, "WAVEfmt "); b.setUint32(16, 16, true);
    b.setUint16(20, 1, true); b.setUint16(22, 1, true); b.setUint32(24, 16000, true); b.setUint32(28, 32000, true);
    b.setUint16(32, 2, true); b.setUint16(34, 16, true); str(36, "data"); b.setUint32(40, 2 * n, true);
    let o = 44;
    for (const c of chunks) {
      for (let i = 0; i < c.length; i++) {
        const v = c[i] < -1 ? -1 : c[i] > 1 ? 1 : c[i];
        b.setInt16(o, v * 32767, true);
        o += 2;
      }
    }
    return new Blob([b], { type: "audio/wav" });
  }
  /* ── Audio / video file transcription ────────────────────────── */
  async function transcribeFile(file) {
    if (!file) return;
    if (!S.ready) { toast("The engine is still waking up — try again in a moment.", "info"); return; }
    if (S.busy || S.starting) { toast("Already working on something — one moment.", "info"); return; }
    if (S.recording) stopMic();
    clearTimeout(S.historyTimer);
    saveHistoryBeforeChange();
    resetTranscript();
    S.fileMode = true; S.file = file; S.mediaName = file.name;
    S.lastTitle = file.name;
    S.busy = true;
    S.follow = true;
    el.paperCrumb.textContent = file.name;
    syncControls();
    progressShow(0, 1);
    setOrbState("processing", "Decoding your audio…");
    setEngine("busy", "Decoding your audio…");
    footStatus("Decoding and converting to 16 kHz mono…");
    let url = null;
    try {
      const tmp = new (window.AudioContext || window.webkitAudioContext)();
      let dec;
      try { dec = await tmp.decodeAudioData(await file.arrayBuffer()); } finally { try { tmp.close(); } catch { /* ignore */ } }
      S.lastDuration = dec.duration;
      url = URL.createObjectURL(file);
      S.mediaUrl = url; S.mediaPara = 0; S.paraDur[0] = dec.duration; S.paraSrc[0] = url;
      loadPlayer(url, 0, file.name);
      el.timeMeta.textContent = fmtClock(dec.duration);
      renderCommitted();
      const off = new OfflineAudioContext(1, Math.max(1, Math.ceil(dec.duration * 16000)), 16000);
      const node = off.createBufferSource();
      node.buffer = dec; node.connect(off.destination); node.start();
      const x = (await off.startRendering()).getChannelData(0).slice();

      const auto = S.selection.mode === "auto";
      let L = auto ? null : S.selection.lang;
      let modelId = auto ? null : S.selection.file;
      if (auto) {
        setOrbState("processing", "Listening for the language…");
        setEngine("busy", "Detecting the spoken language…", false);
        let r = null, first = null, prob = null;
        const sp = speechOnly(x).length / 16000;
        for (const [sec, minP] of [[Math.min(30, sp), 0.6], ...[...LID_AT].reverse()]) {
          if (sec < 0.5) continue;
          r = await verdict(x, sec, minP);
          first = first || r;
          if (r?.sure) break;
        }
        if (r?.sure && r.lang in LID_MAP) {
          L = r.lang; modelId = LID_MAP[L]; prob = r.p; saveLastLid(L);
          setEngine("busy", `Detected ${langLabel(L)} · ${Math.round(r.p * 100)}% sure`, false);
        } else {
          const t = first && !first.sure ? likeliest(first) : null;
          if (t && (t.p >= LID_MOVE || !savedLastLid())) {
            L = t.lang; modelId = LID_MAP[L]; prob = t.p;
            setEngine("busy", `Not certain — going with ${langLabel(L)} · ${Math.round(t.p * 100)}%`, false);
          } else {
            L = lastLang(); modelId = LID_MAP[L]; prob = null;
            setEngine("busy", r?.sure ? `Heard ${langLabel(r.lang)}; no model for it yet — using ${langLabel(L)}` : `Not certain — using ${langLabel(L)}`, false);
          }
        }
        if (!modelId) { L = lastLang(); modelId = LID_MAP[L]; }
        S.sourceProb = prob;
      } else {
        S.sourceProb = null;
      }
      if (!MODEL_BY_ID[modelId]) throw new Error("No speech model is available for that language.");
      S.currentLang = L;
      updateLangCard(); updateLangBadge();
      await getModel(modelId);
      const M = MODEL_BY_ID[modelId];
      progressShow(0, 1);
      setOrbState("processing", `Transcribing in ${langLabel(L)}…`);
      setEngine("busy", `Transcribing in ${langLabel(L)}…`, false);
      footStatus(`Transcribing in ${langLabel(L)} — this runs entirely on your device.`);
      S.worker.postMessage({ type: "file", file: M.file, x, lang: codeFor(M.file, L) }, [x.buffer]);
    } catch (err) {
      console.warn("transcribeFile:", err);
      S.busy = false;
      S.fileProgress = null;
      progressHide();
      setOrbState(S.ready ? "idle" : "error", "Couldn’t read that file — try another format");
      setEngine(S.ready ? "ready" : "error", S.ready ? "Engine ready — that file could not be decoded" : "Engine unavailable");
      footStatus("Couldn’t decode that file. Try WAV, MP3, M4A, FLAC, OGG, WebM or MP4.");
      toast(`Couldn’t transcribe “${file.name}”: ${err?.message || "unsupported format"}`, "error", 6000);
      syncControls();
    }
  }
  function onFileDone(m) {
    S.busy = false;
    S.fileProgress = null;
    progressHide();
    S.processed = true;
    if (m.lang) S.sourceLang = m.lang;
    else if (S.currentLang) S.sourceLang = S.currentLang;
    if (S.selection.mode !== "auto") S.sourceProb = null;
    renderCommitted();
    const rtf = m.rtf > 0 ? 1 / m.rtf : 0;
    const { words } = countStats();
    const label = S.sourceLang ? langLabel(S.sourceLang) : "your file";
    if (words) {
      setEngine("ready", `Transcribed “${S.mediaName}”${rtf ? ` in ${rtf.toFixed(1)}× real time` : ""}`.slice(0, 80));
      setOrbState("idle", `Done — ${words} ${words === 1 ? "word" : "words"}, ready to edit or save`);
      footStatus(`Done — ${words} ${words === 1 ? "word" : "words"} in ${label}${rtf ? ` · ${rtf.toFixed(1)}× faster than real time` : ""} · click a word to play from it`);
      toast(`“${S.mediaName}” is ready — ${words} ${words === 1 ? "word" : "words"} in ${label}.`, "info", 3600);
    } else {
      setEngine("ready", "Finished — no speech found");
      setOrbState("idle", "No speech found in that file");
      footStatus("No speech was detected in that file. Try another take or pick the language by hand.");
      toast("No speech was detected in that file.", "info", 3600);
    }
    updateLangBadge(); updateLangCard(); syncControls();
    scheduleHistorySave();
  }

  /* ── Audio playback & word highlighting ──────────────────────── */
  let nowWord = null;
  function clearNowWord() {
    if (nowWord) nowWord.classList.remove("now");
    nowWord = null;
  }
  function loadPlayer(url, paraIndex, title) {
    const pl = el.player;
    pl.pause();
    el.playerRow.classList.remove("playing");
    pl.src = url;
    pl.dataset.para = String(paraIndex);
    el.playerRow.hidden = false;
    el.playerTitle.textContent = title || "Audio";
    const dur = S.paraDur[paraIndex] || 0;
    el.playerTime.textContent = `0:00 / ${fmtTime(dur)}`;
    el.playerFill.style.width = "0%";
    el.playerKnob.style.left = "0%";
    el.playerTrack.setAttribute("aria-valuenow", "0");
    el.playerTip.textContent = "Click a word to replay from there";
    clearNowWord();
    try { pl.load(); } catch { /* ignore */ }
  }
  function hidePlayer() {
    el.player.pause();
    el.playerRow.classList.remove("playing");
    el.playerRow.hidden = true;
    clearNowWord();
  }
  function pausePlayer() {
    if (!el.player.paused) el.player.pause();
  }
  async function togglePlay() {
    const pl = el.player;
    if (!pl.getAttribute("src")) return;
    if (pl.paused) {
      try { await pl.play(); } catch (err) { toast(`Couldn’t play the audio: ${err.message || err}`, "error"); }
    } else pl.pause();
  }
  function playerDuration() {
    const pl = el.player;
    return isFinite(pl.duration) && pl.duration > 0 ? pl.duration : (S.paraDur[+pl.dataset.para] || S.lastDuration || 0);
  }
  function highlightAt(t, para) {
    let cur = null;
    el.transcript.querySelectorAll(".w.playable").forEach((w) => {
      if (w.dataset.p === para && +w.dataset.t <= t + 0.02) cur = w;
    });
    if (cur !== nowWord) {
      if (nowWord) nowWord.classList.remove("now");
      nowWord = cur;
      if (cur) cur.classList.add("now");
    }
  }
  function updatePlayerUI() {
    const pl = el.player;
    const dur = playerDuration(), t = pl.currentTime || 0;
    const frac = dur > 0 ? clamp(t / dur, 0, 1) : 0;
    el.playerFill.style.width = `${frac * 100}%`;
    el.playerKnob.style.left = `${frac * 100}%`;
    el.playerTrack.setAttribute("aria-valuenow", String(Math.round(frac * 100)));
    el.playerTime.textContent = `${fmtTime(t)} / ${fmtTime(dur)}`;
    highlightAt(t, pl.dataset.para);
  }
  function seekRatio(frac) {
    const pl = el.player, dur = playerDuration();
    if (!dur) return;
    pl.currentTime = clamp(frac, 0, 1) * dur;
    updatePlayerUI();
  }
  function bindPlayer() {
    const pl = el.player;
    el.playerBtn.addEventListener("click", togglePlay);
    pl.addEventListener("play", () => el.playerRow.classList.add("playing"));
    pl.addEventListener("pause", () => el.playerRow.classList.remove("playing"));
    pl.addEventListener("loadedmetadata", () => {
      const pi = +pl.dataset.para;
      if (isFinite(pl.duration) && pl.duration > 0) S.paraDur[pi] = pl.duration;
      updatePlayerUI();
    });
    pl.addEventListener("timeupdate", updatePlayerUI);
    pl.addEventListener("ended", () => {
      el.playerRow.classList.remove("playing");
      el.playerFill.style.width = "0%";
      el.playerKnob.style.left = "0%";
      el.playerTrack.setAttribute("aria-valuenow", "0");
      el.playerTime.textContent = `0:00 / ${fmtTime(playerDuration())}`;
      clearNowWord();
    });
    el.playerTrack.addEventListener("pointerdown", (ev) => {
      const rect = el.playerTrack.getBoundingClientRect();
      seekRatio((ev.clientX - rect.left) / rect.width);
    });
    el.playerTrack.addEventListener("keydown", (ev) => {
      const pl2 = el.player, dur = playerDuration();
      if (ev.key === "ArrowRight" || ev.key === "ArrowLeft") {
        ev.preventDefault();
        pl2.currentTime = clamp((pl2.currentTime || 0) + (ev.key === "ArrowRight" ? 5 : -5), 0, dur);
        updatePlayerUI();
      } else if (ev.key === "Home") { ev.preventDefault(); pl2.currentTime = 0; updatePlayerUI(); }
      else if (ev.key === "End") { ev.preventDefault(); pl2.currentTime = Math.max(0, dur - 0.05); updatePlayerUI(); }
    });
    el.transcript.addEventListener("click", (ev) => {
      if (S.recording || S.editing) return;
      const w = ev.target.closest(".w.playable");
      if (!w) return;
      const pi = +w.dataset.p, t = Math.max(0, +w.dataset.t || 0);
      const url = S.paraSrc[pi];
      if (!url) return;
      if (pl.dataset.para !== String(pi) || pl.src !== url) {
        loadPlayer(url, pi, pi === S.mediaPara ? (S.mediaName || "Audio") : "Audio");
      }
      const go = () => {
        try { pl.currentTime = Math.max(0, t - 0.02); } catch { /* ignore */ }
        updatePlayerUI();
        pl.play().catch((err) => toast(`Couldn’t play the audio: ${err.message || err}`, "error"));
      };
      if (pl.readyState >= 1) go(); else pl.addEventListener("loadedmetadata", go, { once: true });
    });
  }
  /* ── Saving: TXT, Markdown, SRT, VTT, JSON, WAV ──────────────── */
  const pad2 = (n, l = 2) => String(n).padStart(l, "0");
  function stamp(d = new Date()) {
    return `${d.getFullYear()}${pad2(d.getMonth() + 1)}${pad2(d.getDate())}-${pad2(d.getHours())}${pad2(d.getMinutes())}${pad2(d.getSeconds())}`;
  }
  function titleForExport() {
    const t = S.lastTitle && S.lastTitle !== "New transcript" ? S.lastTitle : "Lingolex transcript";
    return t.replace(/\.[a-z0-9]{1,5}$/i, "") || "Lingolex transcript";
  }
  function exportParagraphs() {
    if (S.edited !== null) {
      return S.edited.split(/\n{2,}/).map((s) => s.trim()).filter(Boolean).map((text) => ({ text, words: [] }));
    }
    const out = [];
    for (const words of S.paras) {
      let seg = [];
      const flush = () => {
        if (!seg.length) return;
        const text = wordsToText(seg).trim();
        if (text) out.push({ text, words: seg.filter((w) => w.text !== "\n" && w.text !== "\n\n") });
        seg = [];
      };
      for (const w of words) {
        if (w.plain) { flush(); if (w.text.trim()) out.push({ text: w.text.trim(), words: [] }); continue; }
        if (w.text === "\n\n") { flush(); continue; }
        seg.push(w);
      }
      flush();
    }
    return out;
  }
  const ENDS_SENTENCE = /[.!?。？！।۔…]["'”’)\]]*$/;
  function cuesFromWords(words) {
    const cues = [];
    let cur = [];
    const flush = () => {
      const real = cur.filter((w) => w.text !== "\n" && w.text !== "\n\n");
      if (real.length) {
        const start = Math.max(0, +real[0].start || 0);
        const end = Math.max(start + 0.3, +real[real.length - 1].end || start + 1.2);
        const text = wordsToText(cur).replace(/\s*\n\s*/g, " ").trim();
        if (text) cues.push({ start, end, text });
      }
      cur = [];
    };
    for (const w of words) {
      if (w.text === "\n\n") { flush(); continue; }
      if (!cur.length) { cur.push(w); continue; }
      const real = cur.filter((x) => x.text !== "\n" && x.text !== "\n\n");
      const lastReal = real[real.length - 1];
      const firstReal = real[0];
      const isBreak = w.text === "\n";
      const gap = isBreak ? 0 : (+w.start || 0) - (+(lastReal?.end ?? lastReal?.start) || 0);
      const curText = wordsToText(cur).trim();
      const len = curText.length + (curText && !w.join && !isBreak ? 1 : 0) + w.text.length;
      const tooLong = len > 88;
      const tooSlow = lastReal && firstReal && (+lastReal.end || +lastReal.start || 0) - (+firstReal.start || 0) > 7 && curText.length > 20;
      const sentenceDone = ENDS_SENTENCE.test(curText) && curText.length > 16 && !isBreak;
      const paused = gap > 1.05;
      if (tooLong || tooSlow || sentenceDone || paused) flush();
      cur.push(w);
    }
    flush();
    return cues;
  }
  function cuesFromText(text) {
    const chunks = [];
    for (const para of text.split(/\n+/)) {
      const p = para.trim();
      if (!p) continue;
      const parts = p.match(/[^.!?。？！…]+[.!?。？！…]+["'”’)\]]*|[^.!?。？！…]+$/g) || [p];
      for (let s of parts) {
        s = s.trim();
        if (!s) continue;
        while (s.length > 90) {
          let cut = s.lastIndexOf(" ", 84);
          if (cut < 30) cut = 84;
          chunks.push(s.slice(0, cut).trim());
          s = s.slice(cut).trim();
        }
        if (s) chunks.push(s);
      }
    }
    const totalChars = chunks.reduce((a, c) => a + c.length, 0) || 1;
    const totalWords = chunks.reduce((a, c) => a + c.split(/\s+/).length, 0);
    const totalDur = S.lastDuration > 0 ? S.lastDuration : Math.max(2, totalWords / 2.5);
    let t = 0;
    const cues = [];
    for (const c of chunks) {
      const d = Math.max(0.8, (totalDur * c.length) / totalChars);
      cues.push({ start: t, end: Math.min(totalDur, t + d), text: c });
      t += d;
    }
    return cues;
  }
  function allCues() {
    if (S.edited !== null) return cuesFromText(S.edited);
    const cues = [];
    for (const p of exportParagraphs()) {
      if (!p.words.length) continue;
      cues.push(...cuesFromWords(p.words));
    }
    // Keep cues in order even when a transcript contains several microphone takes (each with its own clock).
    let offset = 0, prevEnd = 0;
    return cues.map((c) => {
      let start = c.start + offset, end = c.end + offset;
      if (start < prevEnd - 0.05) {
        offset += prevEnd - start + 0.1;
        start = c.start + offset; end = c.end + offset;
      }
      prevEnd = Math.max(prevEnd, end);
      return { ...c, start, end };
    });
  }
  const srtTime = (sec) => {
    const ms = Math.max(0, Math.round(sec * 1000));
    const h = Math.floor(ms / 3600000), m = Math.floor((ms % 3600000) / 60000), s = Math.floor((ms % 60000) / 1000), r = ms % 1000;
    return `${pad2(h)}:${pad2(m)}:${pad2(s)},${pad2(r, 3)}`;
  };
  const vttTime = (sec) => srtTime(sec).replace(",", ".");
  function buildExport(format) {
    const text = plainText().trim();
    const paras = exportParagraphs();
    const { words, chars } = countStats();
    const langCode = S.sourceLang || S.currentLang || null;
    const langText = langCode ? langLabel(langCode) : "Language not specified";
    const now = new Date();
    if (format === "txt") return { content: text + "\n", mime: "text/plain;charset=utf-8", ext: "txt" };
    if (format === "md") {
      const dur = S.lastDuration > 0 ? ` · ${fmtTime(S.lastDuration)}` : "";
      const body = paras.map((p) => p.text).join("\n\n");
      const conf = S.sourceProb != null && S.selection.mode === "auto" ? ` (${Math.round(S.sourceProb * 100)}% confident)` : "";
      const md = `# ${titleForExport()}\n\n> ${langText}${conf}${dur} · ${now.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })}\n\n${body}\n\n---\n\n*${words} ${words === 1 ? "word" : "words"} · transcribed on-device with [Lingolex](https://github.com/alexjmoore83-spec/lingolex), powered by [tinyasr](https://github.com/dkaraush/tinyasr).*\n`;
      return { content: md, mime: "text/markdown;charset=utf-8", ext: "md" };
    }
    if (format === "srt") {
      const cues = allCues();
      const content = cues.map((c, i) => `${i + 1}\n${srtTime(c.start)} --> ${srtTime(c.end)}\n${c.text}\n`).join("\n");
      return { content: content || text + "\n", mime: "application/x-subrip;charset=utf-8", ext: "srt" };
    }
    if (format === "vtt") {
      const cues = allCues();
      const content = `WEBVTT\n\n${cues.map((c) => `${vttTime(c.start)} --> ${vttTime(c.end)}\n${c.text}\n`).join("\n")}`;
      return { content, mime: "text/vtt;charset=utf-8", ext: "vtt" };
    }
    if (format === "json") {
      const data = {
        app: "Lingolex",
        schema: 1,
        title: titleForExport(),
        createdAt: now.toISOString(),
        language: { code: langCode, label: langText, confidence: S.selection.mode === "auto" && S.sourceProb != null ? +S.sourceProb.toFixed(4) : null },
        duration: S.lastDuration > 0 ? +S.lastDuration.toFixed(3) : null,
        edited: S.edited !== null,
        text,
        paragraphs: paras.map((p) => ({
          text: p.text,
          words: p.words.map((w) => ({ text: w.text, start: +(+w.start || 0).toFixed(2), end: +(+w.end || 0).toFixed(2), ...(w.join ? { join: true } : {}) })),
        })),
        stats: { words, characters: chars },
        engine: { name: "tinyasr", attribution: "https://github.com/dkaraush/tinyasr", license: "GPL-3.0-or-later" },
      };
      return { content: JSON.stringify(data, null, 2) + "\n", mime: "application/json;charset=utf-8", ext: "json" };
    }
    throw new Error("Unknown export format");
  }
  function downloadFile(name, content, mime) {
    const blob = content instanceof Blob ? content : new Blob([content], { type: mime || "application/octet-stream" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = name;
    a.rel = "noopener";
    a.style.display = "none";
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 4000);
  }
  function exportTranscript(format) {
    toggleDownloadMenu(false);
    if (!plainText().trim()) { toast("There’s nothing to save yet — record or upload something first.", "info"); return; }
    try {
      const { content, mime, ext } = buildExport(format);
      const name = `lingolex-${stamp()}.${ext}`;
      downloadFile(name, content, mime);
      footStatus(`Saved ${name} to your computer.`);
      toast(`Saved ${name}`, "info", 3200);
      announce(`Transcript saved as ${name}`);
    } catch (err) {
      toast(`Couldn’t save the transcript: ${err.message || err}`, "error", 5200);
    }
  }
  function saveWavFile() {
    toggleDownloadMenu(false);
    if (!S.recAudio.length) return;
    const name = `lingolex-recording-${stamp()}.wav`;
    downloadFile(name, wav(S.recAudio), "audio/wav");
    footStatus(`Saved ${name} to your computer.`);
    toast(`Saved ${name}`, "info", 3200);
  }
  async function copyTranscript() {
    const text = plainText().trim();
    if (!text) return;
    let ok = false;
    try {
      if (navigator.clipboard?.writeText) { await navigator.clipboard.writeText(text); ok = true; }
    } catch { ok = false; }
    if (!ok) {
      try {
        const ta = document.createElement("textarea");
        ta.value = text;
        ta.style.position = "fixed"; ta.style.opacity = "0";
        document.body.append(ta);
        ta.select();
        ok = document.execCommand("copy");
        ta.remove();
      } catch { ok = false; }
    }
    if (ok) {
      el.copyBtn.classList.add("copied");
      el.copyBtn.querySelector("span").textContent = "Copied";
      setTimeout(() => { el.copyBtn.classList.remove("copied"); el.copyBtn.querySelector("span").textContent = "Copy"; }, 1700);
      toast("Transcript copied to your clipboard.", "info", 2600);
    } else {
      toast("Your browser blocked clipboard access — use “Save transcript” instead.", "error", 4600);
    }
  }
  function toggleDownloadMenu(force) {
    const open = force !== undefined ? force : el.downloadMenu.hidden;
    el.downloadMenu.hidden = !open;
    el.downloadBtn.setAttribute("aria-expanded", open ? "true" : "false");
  }
  function resetTranscript() {
    if (S.recording) return;
    if (el.player.paused === false) el.player.pause();
    const seen = new Set();
    const revoke = (u) => { if (u && u.startsWith("blob:") && !seen.has(u)) { seen.add(u); URL.revokeObjectURL(u); } };
    S.paraSrc.forEach(revoke);
    revoke(S.mediaUrl);
    S.paras = [[]]; S.paraSrc = [null]; S.paraDur = [0]; S.curPara = 0;
    S.openW = []; S.tail = [];
    S.edited = null; S.editing = false;
    S.fileMode = false; S.file = null; S.fileUrl = null;
    S.mediaUrl = null; S.mediaPara = 0; S.mediaName = "";
    S.recAudio = [];
    S.lastLid = null; S.currentLang = null; S.sourceLang = null; S.sourceProb = null;
    S.lastDuration = 0; S.lastRec = null; S.historyId = null; S.lastTitle = "New transcript"; S.finalCheck = null;
    el.transcript.contentEditable = "false";
    el.transcript.classList.remove("editing");
    el.player.pause();
    el.player.removeAttribute("src");
    try { el.player.load(); } catch { /* ignore */ }
    el.playerRow.hidden = true;
    el.playerRow.classList.remove("playing");
    clearNowWord();
    el.paperCrumb.textContent = "New transcript";
    el.timeMeta.textContent = "00:00";
    el.lidPanel.hidden = true;
    renderCommitted();
    updateLangCard(); updateLangBadge(); syncControls();
  }
  // Persist the current transcript before replacing it (even mid-edit, where the live text is the newest version).
  function saveHistoryBeforeChange() {
    if (!hasContent()) return;
    const wasEditing = S.editing;
    S.editing = false;
    saveHistoryNow();
    S.editing = wasEditing;
  }
  function clearTranscript() {
    if (S.busy || S.starting) return;
    const wasRec = !!S.recording;
    if (wasRec) {
      // Clearing mid-recording throws the take away instead of filing it in the library.
      const rec = S.recording.rec;
      if (rec) rec.cleared = true;
      stopMic();
    }
    clearTimeout(S.historyTimer);
    if (!wasRec) saveHistoryBeforeChange();
    resetTranscript();
    if (S.ready) {
      setOrbState("idle", "Tap the orb and start talking");
      setEngine("ready", "Engine ready — models load on first use");
    }
    footStatus("Cleared. Ready when you are.");
    syncControls();
    announce("Transcript cleared");
  }
  /* ── Language picker ─────────────────────────────────────────── */
  function svgIcon(id, cls = "ic") {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("class", cls);
    svg.setAttribute("aria-hidden", "true");
    const use = document.createElementNS(ns, "use");
    use.setAttribute("href", "#" + id);
    svg.append(use);
    return svg;
  }
  function renderLangList(query = "") {
    const q = String(query || "").trim().toLowerCase();
    const alias = LANG_ALIASES[q] || "";
    const hit = (s) => s.includes(q) || (!!alias && s.includes(alias));
    el.langList.textContent = "";
    let shown = 0, chipCount = 0;
    MODELS.forEach((M) => {
      const packHit = !q || hit(M.name.toLowerCase()) || hit(M.id.toLowerCase());
      const langs = !q || packHit ? M.langs : M.langs.filter((l) =>
        hit(l.code.toLowerCase()) || hit(base(l.code)) || hit(l.label.toLowerCase()) || hit((l.native || "").toLowerCase()));
      if (!langs.length) return;
      shown++;
      chipCount += langs.length;
      const packSelected = S.selection.mode === "manual" && S.selection.file === M.id;
      const pack = document.createElement("div");
      pack.className = "lang-pack" + (packSelected ? " selected" : "");
      const head = document.createElement("div");
      head.className = "lang-pack-head";
      const title = document.createElement("div");
      title.className = "lang-pack-title";
      const strong = document.createElement("strong");
      strong.textContent = M.name;
      const small = document.createElement("small");
      small.textContent = `${M.size.toFixed(0)} MB download`;
      title.append(strong, small);
      head.append(title);
      const chips = document.createElement("div");
      chips.className = "lang-chips";
      for (const l of langs) {
        const selected = packSelected && S.selection.lang === l.code;
        const chip = document.createElement("button");
        chip.type = "button";
        chip.className = "lang-chip" + (selected ? " selected" : "");
        chip.setAttribute("role", "option");
        chip.setAttribute("aria-selected", selected ? "true" : "false");
        chip.dataset.file = M.id;
        chip.dataset.lang = l.code;
        const name = document.createElement("span");
        name.textContent = l.label;
        chip.append(name);
        if (l.native && l.native !== l.label) {
          const nat = document.createElement("span");
          nat.className = "chip-native";
          nat.textContent = l.native;
          nat.dir = "auto";
          chip.append(nat);
        }
        const tick = document.createElement("span");
        tick.className = "choice-tick";
        tick.append(svgIcon("i-check"));
        chip.append(tick);
        chip.addEventListener("click", () => chooseManual(M.id, l.code));
        chips.append(chip);
      }
      pack.append(head, chips);
      el.langList.append(pack);
    });
    const autoSelected = S.selection.mode === "auto";
    el.autoLangCard.classList.toggle("selected", autoSelected);
    el.autoLangCard.setAttribute("aria-pressed", autoSelected ? "true" : "false");
    if (q) el.langCount.textContent = `${shown} ${shown === 1 ? "language pack" : "language packs"} · ${chipCount} ${chipCount === 1 ? "language" : "languages"}`;
    else {
      const voices = MODELS.reduce((n, M) => n + M.langs.length, 0);
      el.langCount.textContent = `${MODELS.length} language packs · ${voices} voices`;
    }
    if (!shown) {
      const empty = document.createElement("div");
      empty.className = "lang-empty";
      const strong = document.createElement("strong");
      strong.textContent = "No match yet";
      empty.append(strong, document.createTextNode(q ? `Nothing here speaks “${query.trim()}” — try a language name, code, or its native spelling.` : "No language packs are loaded."));
      el.langList.append(empty);
    }
  }
  function chooseManual(file, lang) {
    const M = MODEL_BY_ID[file];
    if (!M || !M.langs.some((l) => l.code === lang)) return;
    S.selection = { mode: "manual", file, lang };
    rememberVariant(lang);
    saveSelection();
    closeModal("lang");
    applySelectionChange();
  }
  function chooseAuto() {
    S.selection = { mode: "auto" };
    saveSelection();
    closeModal("lang");
    applySelectionChange();
  }
  function applySelectionChange() {
    if (S.recording) {
      const rec = S.recording.rec;
      if (S.selection.mode === "manual") {
        rec.confirmed = true;
        rec.step = LID_AT.length;
        switchTo(rec, { lang: S.selection.lang, p: 1 }, true, { file: S.selection.file, manual: true });
      } else if (rec) {
        rec.confirmed = false;
        rec.step = 0;
        rec.busy = false;
        S.currentLang = rec.lang;
        updateLangCard(); updateLangBadge();
        autoStep(rec);
      }
    } else {
      updateLangCard(); updateLangBadge();
    }
    if (!el.langModal.hidden) renderLangList(el.langSearch.value);
    if (!S.ready) return;
  }

  /* ── Modals ──────────────────────────────────────────────────── */
  let lastFocus = null;
  function openModal(which) {
    lastFocus = document.activeElement;
    const layer = which === "lang" ? el.langModal : el.historyModal;
    if (which === "lang") { el.langSearch.value = ""; renderLangList(""); }
    else renderHistory();
    layer.hidden = false;
    el.downloadMenu.hidden = true;
    document.body.style.overflow = "hidden";
    const target = which === "lang" ? el.langSearch : layer.querySelector(".modal-close");
    setTimeout(() => target?.focus(), 40);
  }
  function closeModal(which) {
    const layer = which === "lang" ? el.langModal : el.historyModal;
    if (!layer || layer.hidden) return;
    layer.hidden = true;
    if (el.langModal.hidden && el.historyModal.hidden) document.body.style.overflow = "";
    if (lastFocus && document.contains(lastFocus)) { try { lastFocus.focus(); } catch { /* ignore */ } }
    lastFocus = null;
  }

  /* ── History (private, in this browser) ──────────────────────── */
  function loadHistory() {
    try {
      const a = JSON.parse(store.get(LS.history) || "[]");
      return Array.isArray(a) ? a.filter((x) => x && x.id && typeof x.text === "string") : [];
    } catch { return []; }
  }
  function persistHistory(list) {
    try { localStorage.setItem(LS.history, JSON.stringify(list)); return true; }
    catch {
      try { localStorage.setItem(LS.history, JSON.stringify(list.slice(0, 6))); return true; } catch { return false; }
    }
  }
  function saveHistoryNow() {
    if (S.editing || S.recording) return;
    const text = plainText().trim();
    const existing = loadHistory();
    if (!text) {
      if (S.historyId) { persistHistory(existing.filter((x) => x.id !== S.historyId)); renderHistory(); }
      return;
    }
    const prev = existing.find((x) => x.id === S.historyId);
    const id = S.historyId || `h${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
    S.historyId = id;
    const lang = S.sourceLang || S.currentLang || null;
    const item = {
      id,
      ts: prev?.ts || Date.now(),
      updated: Date.now(),
      title: titleForExport(),
      lang,
      langLabel: lang ? langLabel(lang) : "",
      text,
      words: countStats().words,
      duration: +(S.lastDuration || 0).toFixed(2),
      source: S.fileMode ? "file" : "mic",
    };
    const list = [item, ...existing.filter((x) => x.id !== id)].slice(0, MAX_HISTORY);
    const ok = persistHistory(list);
    renderHistory();
    if (!ok) console.warn("Lingolex: history storage is full; keeping it in memory for this visit.");
  }
  function scheduleHistorySave() {
    if (S.editing) return;
    clearTimeout(S.historyTimer);
    S.historyTimer = setTimeout(() => {
      if (!S.recording && !S.busy && !S.editing) saveHistoryNow();
    }, 450);
  }
  function removeHistoryEntry(id) {
    if (!id) return;
    persistHistory(loadHistory().filter((x) => x.id !== id));
    if (S.historyId === id) S.historyId = null;
    renderHistory();
  }
  function renderHistory() {
    const list = loadHistory();
    el.historyList.textContent = "";
    if (!list.length) {
      const empty = document.createElement("div");
      empty.className = "history-empty";
      empty.innerHTML = `<span class="empty-art" aria-hidden="true"><span class="empty-orbit eo1"></span><span class="empty-orbit eo2"></span><span class="empty-bars"><i></i><i></i><i></i><i></i><i></i><i></i><i></i></span></span><strong>Nothing here yet.</strong><span>Transcripts you record or upload are kept here, in this browser only.</span>`;
      el.historyList.append(empty);
      return;
    }
    for (const item of list) {
      const card = document.createElement("article");
      card.className = "history-item" + (item.id === S.historyId ? " current" : "");
      const top = document.createElement("div");
      top.className = "history-item-top";
      const left = document.createElement("span");
      left.textContent = `${item.langLabel || "Transcript"} · ${item.words || 0} ${item.words === 1 ? "word" : "words"}`;
      const right = document.createElement("span");
      right.textContent = fmtAgo(item.updated || item.ts);
      top.append(left, right);
      const h3 = document.createElement("h3");
      h3.textContent = item.title || "Transcript";
      const p = document.createElement("p");
      p.textContent = item.text.slice(0, 220);
      // RTL text in previews should flow by its own direction
      p.dir = "auto";
      const actions = document.createElement("div");
      actions.className = "history-item-actions";
      const open = document.createElement("button");
      open.type = "button";
      open.dataset.act = "open";
      open.dataset.id = item.id;
      open.append(svgIcon("i-arrow"), document.createTextNode("Open transcript"));
      const del = document.createElement("button");
      del.type = "button";
      del.className = "del";
      del.dataset.act = "delete";
      del.dataset.id = item.id;
      del.setAttribute("aria-label", "Delete transcript");
      del.append(svgIcon("i-trash"), document.createTextNode("Delete"));
      actions.append(open, del);
      card.append(top, h3, p, actions);
      el.historyList.append(card);
    }
  }
  function openHistoryEntry(id) {
    const item = loadHistory().find((x) => x.id === id);
    if (!item) return;
    if (S.busy || S.starting) { toast("One moment — still finishing the current job.", "info"); return; }
    if (S.recording) stopMic();
    clearTimeout(S.historyTimer);
    if (S.historyId !== item.id) saveHistoryBeforeChange();
    resetTranscript();
    S.historyId = item.id;
    S.edited = item.text;
    S.lastTitle = item.title || "Transcript";
    S.lastDuration = item.duration || 0;
    S.sourceLang = item.lang || null;
    S.sourceProb = null;
    S.fileMode = item.source === "file";
    el.paperCrumb.textContent = S.lastTitle;
    el.timeMeta.textContent = fmtClock(S.lastDuration);
    S.follow = false;
    renderCommitted();
    updateLangBadge(); updateLangCard(); syncControls();
    el.transcriptScroll.scrollTop = 0;
    footStatus(`Opened “${S.lastTitle}” from your library. You can edit, copy or save it again.`);
    closeModal("history");
    announce(`Opened ${S.lastTitle}`);
  }
  /* ── Theme ───────────────────────────────────────────────────── */
  function setTheme(t, persist = true) {
    document.documentElement.dataset.theme = t;
    if (persist) store.set(LS.theme, t);
    el.themeBtn.setAttribute("aria-label", t === "dark" ? "Switch to light theme" : "Switch to dark theme");
    el.themeBtn.title = t === "dark" ? "Switch to light theme" : "Switch to dark theme";
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute("content", t === "dark" ? "#0b0913" : "#F4EFE4");
  }

  /* ── Event wiring ────────────────────────────────────────────── */
  const anyModalOpen = () => !el.langModal.hidden || !el.historyModal.hidden;
  const isTypingTarget = (t) => !!t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);
  function closeTopModal() {
    if (!el.historyModal.hidden) closeModal("history");
    else if (!el.langModal.hidden) closeModal("lang");
  }
  function trapFocus(ev) {
    const layer = !el.historyModal.hidden ? el.historyModal : el.langModal;
    const focusables = [...layer.querySelectorAll('button, [href], input, [tabindex]:not([tabindex="-1"])')]
      .filter((x) => !x.disabled && x.offsetParent !== null);
    if (!focusables.length) return;
    const first = focusables[0], last = focusables[focusables.length - 1];
    if (ev.shiftKey && document.activeElement === first) { ev.preventDefault(); last.focus(); }
    else if (!ev.shiftKey && document.activeElement === last) { ev.preventDefault(); first.focus(); }
  }
  function bindEvents() {
    el.orbBtn.addEventListener("click", toggleRecord);
    el.recordBtn.addEventListener("click", toggleRecord);
    el.uploadBtn.addEventListener("click", () => el.fileInput.click());
    el.fileInput.addEventListener("change", () => {
      const f = el.fileInput.files?.[0];
      el.fileInput.value = "";
      if (f) transcribeFile(f);
    });

    // Drag & drop anywhere on the page
    let dragDepth = 0;
    const hasFiles = (ev) => [...(ev.dataTransfer?.types || [])].includes("Files");
    window.addEventListener("dragenter", (ev) => {
      if (!hasFiles(ev)) return;
      ev.preventDefault();
      dragDepth++;
      document.body.classList.add("is-dragging");
    });
    window.addEventListener("dragover", (ev) => {
      if (!hasFiles(ev)) return;
      ev.preventDefault();
      if (ev.dataTransfer) ev.dataTransfer.dropEffect = S.busy || !S.ready ? "none" : "copy";
    });
    window.addEventListener("dragleave", (ev) => {
      if (!hasFiles(ev)) return;
      dragDepth = Math.max(0, dragDepth - 1);
      if (!dragDepth) document.body.classList.remove("is-dragging");
    });
    window.addEventListener("drop", (ev) => {
      if (!hasFiles(ev)) return;
      ev.preventDefault();
      dragDepth = 0;
      document.body.classList.remove("is-dragging");
      const f = ev.dataTransfer?.files?.[0];
      if (f) transcribeFile(f);
    });

    // Language dialog
    el.langBtn.addEventListener("click", () => openModal("lang"));
    el.autoLangCard.addEventListener("click", chooseAuto);
    el.autoLangCard.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); chooseAuto(); }
    });
    el.langSearch.addEventListener("input", () => renderLangList(el.langSearch.value));
    el.langSearch.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter") {
        ev.preventDefault();
        const first = el.langList.querySelector(".lang-chip");
        if (first) { first.focus(); first.click(); }
      } else if (ev.key === "ArrowDown") {
        ev.preventDefault();
        const first = el.langList.querySelector(".lang-chip");
        if (first) first.focus();
      }
    });
    el.historyBtn.addEventListener("click", () => openModal("history"));
    $$("[data-close]").forEach((b) => b.addEventListener("click", () => closeModal(b.dataset.close)));
    el.historyList.addEventListener("click", (ev) => {
      const btn = ev.target.closest("[data-act]");
      if (!btn) return;
      if (btn.dataset.act === "open") openHistoryEntry(btn.dataset.id);
      else if (btn.dataset.act === "delete") removeHistoryEntry(btn.dataset.id);
    });

    // Transcript controls
    el.editBtn.addEventListener("click", () => (S.editing ? exitEdit() : enterEdit()));
    el.copyBtn.addEventListener("click", copyTranscript);
    el.clearBtn.addEventListener("click", clearTranscript);
    el.downloadBtn.addEventListener("click", (ev) => { ev.stopPropagation(); toggleDownloadMenu(); });
    el.downloadMenu.addEventListener("click", (ev) => {
      const item = ev.target.closest("[data-format]");
      if (item) exportTranscript(item.dataset.format);
    });
    el.saveWavBtn.addEventListener("click", saveWavFile);
    document.addEventListener("click", (ev) => {
      if (!ev.target.closest?.(".menu-wrap")) toggleDownloadMenu(false);
    });

    // Inline editing
    el.transcript.addEventListener("input", () => {
      if (!S.editing) return;
      S.edited = el.transcript.innerText.replace(/\u00a0/g, " ");
      updateEmptyState();
      updateStats();
    });
    el.transcript.addEventListener("paste", (ev) => {
      if (!S.editing) return;
      ev.preventDefault();
      const text = ev.clipboardData?.getData("text/plain") || "";
      if (text && !document.execCommand("insertText", false, text)) {
        const sel = window.getSelection();
        if (sel && sel.rangeCount) {
          const range = sel.getRangeAt(0);
          range.deleteContents();
          range.insertNode(document.createTextNode(text));
          range.collapse(false);
          sel.removeAllRanges();
          sel.addRange(range);
        }
      }
    });
    el.transcript.addEventListener("keydown", (ev) => {
      if (!S.editing) return;
      if (ev.key === "Escape" || ((ev.metaKey || ev.ctrlKey) && ev.key === "Enter")) { ev.preventDefault(); exitEdit(); }
    });

    // Keep following new words unless the reader scrolled up
    el.transcriptScroll.addEventListener("scroll", () => {
      if (S.editing) return;
      const sc = el.transcriptScroll;
      S.follow = sc.scrollTop + sc.clientHeight >= sc.scrollHeight - 70;
    });

    el.themeBtn.addEventListener("click", () => {
      setTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark");
    });

    document.addEventListener("keydown", (ev) => {
      const t = ev.target;
      if (ev.key === "Escape") {
        if (anyModalOpen()) { ev.preventDefault(); closeTopModal(); return; }
        if (!el.downloadMenu.hidden) { toggleDownloadMenu(false); el.downloadBtn.focus(); return; }
        if (S.editing) { ev.preventDefault(); exitEdit(); return; }
      }
      if (ev.key === "Tab" && anyModalOpen()) { trapFocus(ev); return; }
      if ((ev.metaKey || ev.ctrlKey) && !ev.altKey && (ev.key || "").toLowerCase() === "k" && !anyModalOpen()) {
        ev.preventDefault();
        if (S.ready && !S.busy && !S.starting) openModal("lang");
        return;
      }
      if (ev.code === "Space" && !ev.repeat && !isTypingTarget(t) && !anyModalOpen() && !t.closest?.("button, a, [role=button], [role=menuitem], [tabindex]")) {
        if (S.ready && (S.recording || (!S.busy && !S.starting))) { ev.preventDefault(); toggleRecord(); }
      }
    });

    window.addEventListener("pagehide", () => {
      if (!S.recording && !S.editing) { clearTimeout(S.historyTimer); saveHistoryNow(); }
    });
  }

  /* ── Reactive orb visualiser ─────────────────────────────────── */
  const VIZ = { ctx: null, w: 0, h: 0, dpr: 1, level: 0, freq: null };
  const PALETTE = [[255, 98, 92], [255, 179, 71], [255, 95, 162], [167, 92, 255], [79, 140, 255], [43, 201, 242], [72, 236, 181], [255, 209, 92], [255, 98, 92]];
  function paletteAt(f) {
    const n = PALETTE.length - 1;
    const x = (((f % 1) + 1) % 1) * n;
    const i = Math.min(n - 1, Math.floor(x)), k = x - i;
    const a = PALETTE[i], b = PALETTE[i + 1];
    return [Math.round(a[0] + (b[0] - a[0]) * k), Math.round(a[1] + (b[1] - a[1]) * k), Math.round(a[2] + (b[2] - a[2]) * k)];
  }
  function resizeOrb() {
    const c = el.orbCanvas, r = el.orbStage.getBoundingClientRect();
    const w = Math.max(1, Math.round(r.width)), h = Math.max(1, Math.round(r.height));
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    if (VIZ.w === w && VIZ.h === h && VIZ.dpr === dpr) return;
    VIZ.w = w; VIZ.h = h; VIZ.dpr = dpr;
    c.width = Math.round(w * dpr);
    c.height = Math.round(h * dpr);
  }
  function drawOrb(ms) {
    requestAnimationFrame(drawOrb);
    const ctx = VIZ.ctx;
    if (!ctx || !VIZ.w) return;
    const t = ms / 1000;
    const reduce = window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches;
    const rec = S.recording;
    let target = 0;
    if (rec?.analyser) {
      const a = rec.analyser;
      const data = VIZ.freq && VIZ.freq.length === a.frequencyBinCount ? VIZ.freq : (VIZ.freq = new Uint8Array(a.frequencyBinCount));
      a.getByteFrequencyData(data);
      let sum = 0;
      const bins = Math.min(40, data.length);
      for (let i = 1; i <= bins; i++) sum += data[i];
      target = clamp((sum / (bins * 255)) * 2.3, 0, 1);
    } else if (rec) {
      target = 0.32 + 0.1 * Math.sin(t * 3.6);
    }
    VIZ.level += (target - VIZ.level) * (target > VIZ.level ? 0.28 : 0.07);
    const { w, h, dpr } = VIZ;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    const cx = w / 2, cy = h / 2;
    const bars = 76, r0 = 85;
    const dark = document.documentElement.dataset.theme === "dark";
    ctx.lineCap = "round";
    for (let i = 0; i < bars; i++) {
      const f = i / bars;
      const ang = f * Math.PI * 2 - Math.PI / 2;
      const wob = 0.5 + 0.5 * Math.sin(ang * 5 + t * 1.5) * Math.cos(ang * 3 - t * 1.05);
      const idle = 0.18 + 0.14 * wob + 0.05 * Math.sin(t * 0.8 + ang * 2);
      let amp = rec ? Math.min(1.15, 0.16 + 0.1 * wob + VIZ.level * (0.32 + 0.78 * Math.pow(wob, 0.8)) * 1.15) : idle;
      if (reduce) amp = Math.min(amp, 0.35);
      const len = 3.5 + amp * (rec ? 38 : 15);
      const ca = Math.cos(ang), sa = Math.sin(ang);
      const c = paletteAt(f);
      const alpha = rec ? 0.78 + 0.2 * Math.min(amp, 1) : 0.55 + 0.2 * wob;
      ctx.strokeStyle = `rgba(${c[0]},${c[1]},${c[2]},${alpha.toFixed(3)})`;
      ctx.lineWidth = rec ? 2.6 + Math.min(amp, 1) * 0.8 : 2.2;
      ctx.beginPath();
      ctx.moveTo(cx + ca * r0, cy + sa * r0);
      ctx.lineTo(cx + ca * (r0 + len), cy + sa * (r0 + len));
      ctx.stroke();
    }
    if (rec) {
      ctx.lineWidth = 1.2;
      ctx.strokeStyle = dark ? "rgba(255,255,255,0.13)" : "rgba(90,50,150,0.10)";
      ctx.beginPath();
      ctx.arc(cx, cy, r0 - 7 + VIZ.level * 2, 0, Math.PI * 2);
      ctx.stroke();
    }
  }
  function initOrb() {
    VIZ.ctx = el.orbCanvas.getContext("2d");
    resizeOrb();
    if (window.ResizeObserver) new ResizeObserver(resizeOrb).observe(el.orbStage);
    window.addEventListener("resize", resizeOrb);
    requestAnimationFrame(drawOrb);
  }

  /* ── Start-up ────────────────────────────────────────────────── */
  async function start() {
    let theme = store.get(LS.theme);
    if (theme !== "light" && theme !== "dark") {
      theme = window.matchMedia?.("(prefers-color-scheme: dark)")?.matches ? "dark" : "light";
    }
    setTheme(theme, false);
    bindPlayer();
    bindEvents();
    initOrb();
    renderHistory();
    updateActionState();
    footStatus("Waking up the on-device engine…");

    // Threads need cross-origin isolation (COOP/COEP), which GitHub Pages can't send: the service worker adds them.
    // First visit under the worker reloads once; if isolation still fails the page simply runs on one thread.
    if (!self.crossOriginIsolated && window.isSecureContext && "serviceWorker" in navigator) {
      try {
        await navigator.serviceWorker.register("sw.js");
        await navigator.serviceWorker.ready;
        let tried = false;
        try {
          tried = sessionStorage.getItem(LS.coi) === "1";
          sessionStorage.setItem(LS.coi, "1");
        } catch { /* storage blocked */ }
        if (!tried) { location.reload(); return; }
        console.info("Lingolex: cross-origin isolation is unavailable — using the single-thread engine.");
      } catch (err) {
        console.warn("Lingolex service worker:", err);
      }
    }
    try {
      await boot();
    } catch (err) {
      console.error("Lingolex boot:", err);
      S.bootError = String(err?.message || err);
      progressHide();
      setEngine("error", `Couldn’t start: ${S.bootError}`);
      setOrbState("error", "The engine couldn’t load");
      footStatus("The engine couldn’t start. Check your connection and reload the page.");
      toast(`Lingolex couldn’t start: ${S.bootError}`, "error", 7000);
      syncControls();
    }
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start, { once: true });
  else start();
})();
