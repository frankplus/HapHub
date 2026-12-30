(function () {
  'use strict';
  if (window.__hapHubTranslate) {
    return;
  }

  var CJK_RE = /[\u3400-\u9fff\uf900-\ufaff]/;
  var SKIP_TAGS = {
    SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, TEXTAREA: 1, CODE: 1, PRE: 1,
    IFRAME: 1, OBJECT: 1, SVG: 1, CANVAS: 1, TEMPLATE: 1
  };
  var ATTRS = ['placeholder', 'title', 'aria-label'];
  var MAX_BATCH_STRINGS = 48;
  var MAX_BATCH_CHARS = 3600;
  var CONCURRENCY = 2;
  var BRIDGE = 'hapHubBridge';

  var state = {
    enabled: false,
    seq: 0,
    session: 0,
    cache: Object.create(null),
    nodeRecords: new Map(),
    attrRecords: new Map(),
    attrList: [],
    recordsByOriginal: new Map(),
    queue: [],
    queued: new Set(),
    pending: new Map(),
    active: 0,
    translatedCount: 0,
    lastError: '',
    observer: null,
    scanTimer: 0,
    pendingNodes: []
  };

  function hasBridge() {
    var bridge = window[BRIDGE];
    return !!(bridge && typeof bridge.translate === 'function');
  }

  function reportStatus() {
    var bridge = window[BRIDGE];
    if (!bridge || typeof bridge.status !== 'function') {
      return;
    }
    var status = 'done';
    if (!state.enabled) {
      status = 'off';
    } else if (state.lastError) {
      status = 'error';
    } else if (state.active > 0 || state.queue.length > 0 || state.scanTimer !== 0) {
      status = 'translating';
    }
    var msg = {
      state: status,
      count: state.translatedCount,
      error: state.lastError
    };
    try {
      bridge.status(JSON.stringify(msg));
    } catch (e) {
      // Bridge is gone; nothing to report to.
    }
  }

  function hasCjk(text) {
    return typeof text === 'string' && CJK_RE.test(text);
  }

  function isEligibleParent(el) {
    if (!el || el.nodeType !== 1) {
      return false;
    }
    var tag = (el.tagName || '').toUpperCase();
    if (SKIP_TAGS[tag]) {
      return false;
    }
    if (el.closest) {
      if (el.closest('[translate="no"], .notranslate, [contenteditable="true"], [contenteditable=""]')) {
        return false;
      }
    }
    return true;
  }

  function addRecord(original, record) {
    var list = state.recordsByOriginal.get(original);
    if (!list) {
      list = [];
      state.recordsByOriginal.set(original, list);
    }
    list.push(record);
  }

  function scheduleNode(node) {
    if (!state.enabled || !node) {
      return;
    }
    state.pendingNodes.push(node);
    if (state.scanTimer === 0) {
      state.scanTimer = setTimeout(flushScan, 180);
      reportStatus();
    }
  }

  function enqueue(original) {
    if (state.lastError) {
      return;
    }
    if (state.cache[original] !== undefined) {
      return;
    }
    if (state.queued.has(original)) {
      return;
    }
    state.queued.add(original);
    state.queue.push(original);
  }

  function applyOne(record, translation) {
    if (!state.enabled || !record || !record.active) {
      return false;
    }
    if (record.kind === 'text') {
      var node = record.node;
      if (!node || !node.isConnected || node.nodeType !== 3) {
        return false;
      }
      if (node.nodeValue !== record.lastWritten) {
        scheduleNode(node);
        return false;
      }
      var next = record.leading + translation + record.trailing;
      if (node.nodeValue === next) {
        record.translated = translation;
        return true;
      }
      try {
        node.nodeValue = next;
      } catch (e) {
        return false;
      }
      record.translated = translation;
      record.lastWritten = next;
      if (!record.counted) {
        record.counted = true;
        state.translatedCount++;
      }
      return true;
    }
    if (record.kind === 'attr') {
      var el = record.el;
      if (!el || !el.isConnected) {
        return false;
      }
      var current = null;
      try {
        current = el.getAttribute(record.attr);
      } catch (e) {
        return false;
      }
      if (current !== record.lastWritten) {
        scheduleNode(el);
        return false;
      }
      try {
        el.setAttribute(record.attr, translation);
      } catch (e) {
        return false;
      }
      record.translated = translation;
      record.lastWritten = translation;
      if (!record.counted) {
        record.counted = true;
        state.translatedCount++;
      }
      return true;
    }
    return false;
  }

  function processTextNode(node) {
    if (!state.enabled || !node || node.nodeType !== 3 || !node.isConnected) {
      return;
    }
    if (!isEligibleParent(node.parentElement)) {
      return;
    }
    var text = node.nodeValue || '';
    var existing = state.nodeRecords.get(node);
    if (existing) {
      if (existing.lastWritten === text) {
        return;
      }
      existing.active = false;
      state.nodeRecords.delete(node);
    }
    if (!hasCjk(text)) {
      return;
    }
    var match = /^(\s*)([\s\S]*?)(\s*)$/.exec(text);
    if (!match) {
      return;
    }
    var core = match[2];
    if (!hasCjk(core)) {
      return;
    }
    var record = {
      kind: 'text',
      node: node,
      original: core,
      leading: match[1],
      trailing: match[3],
      translated: null,
      lastWritten: text,
      counted: false,
      active: true
    };
    state.nodeRecords.set(node, record);
    addRecord(core, record);
    var cached = state.cache[core];
    if (cached !== undefined) {
      applyOne(record, cached);
    } else {
      enqueue(core);
    }
  }

  function processAttributes(el) {
    if (!state.enabled || !el || el.nodeType !== 1 || !isEligibleParent(el)) {
      return;
    }
    for (var i = 0; i < ATTRS.length; i++) {
      var name = ATTRS[i];
      var value = null;
      try {
        value = el.getAttribute(name);
      } catch (e) {
        value = null;
      }
      if (!hasCjk(value)) {
        continue;
      }
      var perEl = state.attrRecords.get(el);
      var existing = perEl ? perEl[name] : null;
      if (existing) {
        if (existing.lastWritten === value) {
          continue;
        }
        existing.active = false;
      }
      var record = {
        kind: 'attr',
        el: el,
        attr: name,
        original: value,
        translated: null,
        lastWritten: value,
        counted: false,
        active: true
      };
      if (!perEl) {
        perEl = Object.create(null);
        state.attrRecords.set(el, perEl);
      }
      perEl[name] = record;
      state.attrList.push(record);
      addRecord(value, record);
      var cached = state.cache[value];
      if (cached !== undefined) {
        applyOne(record, cached);
      } else {
        enqueue(value);
      }
    }
  }

  function scanRoot(root) {
    if (!state.enabled || !root) {
      return;
    }
    if (root.nodeType === 3) {
      processTextNode(root);
      return;
    }
    if (root.nodeType !== 1 && root.nodeType !== 9 && root.nodeType !== 11) {
      return;
    }
    if (root.nodeType === 1) {
      processAttributes(root);
    }
    var walker = document.createTreeWalker(root, 5, null, false);
    var node = walker.nextNode();
    while (node) {
      if (node.nodeType === 3) {
        processTextNode(node);
      } else if (node.nodeType === 1) {
        processAttributes(node);
      }
      node = walker.nextNode();
    }
  }

  function failRequest(id, message) {
    if (state.pending.has(id)) {
      state.pending.delete(id);
      state.active = Math.max(0, state.active - 1);
    }
    state.lastError = message || 'Translation failed';
    state.queue.length = 0;
    state.queued.clear();
    reportStatus();
  }

  function sendBatch(batch) {
    var id = 'r' + (++state.seq) + '_' + Date.now();
    state.pending.set(id, { batch: batch, session: state.session });
    state.active++;
    reportStatus();
    try {
      if (!hasBridge()) {
        throw new Error('Translation bridge unavailable');
      }
      window[BRIDGE].translate(id, JSON.stringify(batch));
    } catch (err) {
      failRequest(id, err && err.message ? err.message : String(err));
    }
  }

  function pump() {
    if (!state.enabled) {
      return;
    }
    while (state.active < CONCURRENCY && state.queue.length > 0) {
      var batch = [];
      var chars = 0;
      while (state.queue.length > 0) {
        var next = state.queue[0];
        if (batch.length > 0 &&
          (batch.length >= MAX_BATCH_STRINGS || chars + next.length > MAX_BATCH_CHARS)) {
          break;
        }
        state.queue.shift();
        state.queued.delete(next);
        if (state.cache[next] !== undefined) {
          continue;
        }
        batch.push(next);
        chars += next.length;
      }
      if (batch.length > 0) {
        sendBatch(batch);
      }
    }
    reportStatus();
  }

  function flushScan() {
    state.scanTimer = 0;
    if (!state.enabled) {
      state.pendingNodes.length = 0;
      return;
    }
    var nodes = state.pendingNodes;
    state.pendingNodes = [];
    for (var i = 0; i < nodes.length; i++) {
      var node = nodes[i];
      if (!node) {
        continue;
      }
      if (node.nodeType === 3) {
        processTextNode(node);
      } else if (node.nodeType === 1 && node.isConnected) {
        scanRoot(node);
      }
    }
    pump();
  }

  function onMutations(mutations) {
    if (!state.enabled) {
      return;
    }
    var added = false;
    for (var i = 0; i < mutations.length; i++) {
      var m = mutations[i];
      if (m.type === 'characterData') {
        var target = m.target;
        if (target && target.nodeType === 3) {
          var rec = state.nodeRecords.get(target);
          if (rec && rec.lastWritten === target.nodeValue) {
            continue;
          }
          state.pendingNodes.push(target);
          added = true;
        }
      } else if (m.type === 'childList') {
        for (var j = 0; j < m.addedNodes.length; j++) {
          var node = m.addedNodes[j];
          if (node && (node.nodeType === 1 || node.nodeType === 3)) {
            state.pendingNodes.push(node);
            added = true;
          }
        }
      }
    }
    if (!added) {
      return;
    }
    if (state.scanTimer === 0) {
      state.scanTimer = setTimeout(flushScan, 180);
      reportStatus();
    }
  }

  function restoreAll() {
    state.nodeRecords.forEach(function (record, node) {
      if (!record || !record.active || !node || !node.isConnected) {
        return;
      }
      if (record.lastWritten !== null && node.nodeValue === record.lastWritten) {
        try {
          node.nodeValue = record.leading + record.original + record.trailing;
        } catch (e) {
          // Ignore restore errors.
        }
      }
    });
    for (var i = 0; i < state.attrList.length; i++) {
      var rec = state.attrList[i];
      if (!rec || !rec.active || !rec.el || !rec.el.isConnected) {
        continue;
      }
      var current = null;
      try {
        current = rec.el.getAttribute(rec.attr);
      } catch (e) {
        current = null;
      }
      if (current === rec.lastWritten) {
        try {
          rec.el.setAttribute(rec.attr, rec.original);
        } catch (e) {
          // Ignore restore errors.
        }
      }
    }
    state.nodeRecords.clear();
    state.attrRecords.clear();
    state.attrList = [];
    state.recordsByOriginal.clear();
  }

  function enable() {
    if (!hasBridge()) {
      state.lastError = 'Translation bridge unavailable';
      reportStatus();
      return;
    }
    state.lastError = '';
    if (state.enabled) {
      scanRoot(document.body || document.documentElement);
      pump();
      return;
    }
    state.enabled = true;
    state.session++;
    state.translatedCount = 0;
    scanRoot(document.body || document.documentElement);
    if (window.MutationObserver && !state.observer) {
      state.observer = new MutationObserver(onMutations);
      state.observer.observe(document.documentElement || document, {
        childList: true,
        subtree: true,
        characterData: true
      });
    }
    pump();
  }

  function disable() {
    state.enabled = false;
    state.session++;
    state.pending.clear();
    state.active = 0;
    state.queue.length = 0;
    state.queued.clear();
    state.pendingNodes.length = 0;
    if (state.scanTimer !== 0) {
      clearTimeout(state.scanTimer);
      state.scanTimer = 0;
    }
    if (state.observer) {
      state.observer.disconnect();
      state.observer = null;
    }
    restoreAll();
    state.lastError = '';
    state.translatedCount = 0;
    reportStatus();
  }

  window.__hapHubTranslateCb = function (id, payload) {
    var pending = state.pending.get(id);
    if (!pending) {
      return;
    }
    state.pending.delete(id);
    state.active = Math.max(0, state.active - 1);
    if (pending.session !== state.session || !state.enabled) {
      reportStatus();
      return;
    }
    var result = null;
    try {
      result = JSON.parse(payload);
    } catch (e) {
      result = null;
    }
    if (!result || !result.ok) {
      failRequest(id, result && result.error ? String(result.error) : 'Translation failed');
      return;
    }
    var translations = result.translations || [];
    for (var i = 0; i < pending.batch.length; i++) {
      var original = pending.batch[i];
      var translated = typeof translations[i] === 'string' ? translations[i] : original;
      state.cache[original] = translated;
      var records = state.recordsByOriginal.get(original);
      if (records) {
        for (var j = 0; j < records.length; j++) {
          applyOne(records[j], translated);
        }
      }
    }
    pump();
  };

  window.__hapHubTranslate = {
    enable: enable,
    disable: disable,
    resetCache: function () {
      state.cache = Object.create(null);
    }
  };
})();
