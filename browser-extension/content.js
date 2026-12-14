(() => {
  const PET_STATE_URL = "http://127.0.0.1:23334/state";
  const host = location.hostname.toLowerCase();

  let provider = "chatgpt";
  let displayName = "ChatGPT";
  if (host.includes("gemini.google.com") || host.includes("aistudio.google.com")) {
    provider = "antigravity";
    displayName = "Gemini";
  } else if (host.includes("claude.ai")) {
    provider = "claude";
    displayName = "Claude";
  }

  let lastKey = "";
  let wasGenerating = false;

  function cleanTitle() {
    const raw = (document.title || "")
      .replace(/\s*[-–|]\s*(Google Gemini|Gemini|Google AI Studio|ChatGPT|Claude).*$/i, "")
      .replace(/^(Google Gemini|Gemini|Google AI Studio|ChatGPT|Claude)\s*[-–|:]?\s*/i, "")
      .trim();
    if (!raw || /^(new chat|nova conversa|untitled)$/i.test(raw)) return "";
    return raw.length > 44 ? raw.slice(0, 44).trim() + "…" : raw;
  }

  function isGeneratingNow() {
    if (provider === "antigravity") {
      return Boolean(
        document.querySelector('button[aria-label*="Stop" i]') ||
        document.querySelector('button[aria-label*="Parar" i]') ||
        document.querySelector('button[mattooltip*="Stop" i]') ||
        document.querySelector('button[mattooltip*="Parar" i]') ||
        document.querySelector('.stop-icon, .blue-circle-stop, [data-test-id="stop-button"]') ||
        document.querySelector('model-response[aria-busy="true"], message-content[aria-busy="true"]')
      );
    }
    if (provider === "claude") {
      return Boolean(
        document.querySelector('button[aria-label*="Stop" i]') ||
        document.querySelector('button[aria-label*="Parar" i]') ||
        document.querySelector('[data-is-streaming="true"]')
      );
    }
    return Boolean(
      document.querySelector('button[data-testid="stop-button"]') ||
      document.querySelector('button[aria-label*="Stop" i]') ||
      document.querySelector('button[aria-label*="Parar" i]')
    );
  }

  function detectActiveSubstate() {
    const searchSel = '[data-testid*="search" i], [aria-label*="Searching" i], [aria-label*="Pesquisando" i]';
    if (document.querySelector(searchSel)) {
      return { state: "searching", label: `${displayName} searching...` };
    }
    const thinkSel = '[data-testid*="thinking" i], [aria-label*="Thinking" i], [aria-label*="Pensando" i], model-thoughts[aria-busy="true"]';
    if (document.querySelector(thinkSel)) {
      return { state: "thinking", label: `${displayName} thinking...` };
    }
    return { state: "working", label: `${displayName} writing...` };
  }

  function postPet(state, label) {
    const key = `${provider}:${state}:${label}`;
    if (key === lastKey) return;
    lastKey = key;
    fetch(PET_STATE_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ state, label, provider })
    }).catch(() => {});
  }

  function tick() {
    const generating = isGeneratingNow();
    if (generating) {
      wasGenerating = true;
      const sub = detectActiveSubstate();
      postPet(sub.state, sub.label);
    } else if (wasGenerating) {
      wasGenerating = false;
      const title = cleanTitle();
      const label = title ? `Finished: ${title}` : `${displayName} finished!`;
      postPet("happy", label);
    }
  }

  function syncFocusSkin() {
    if (!document.hidden && !wasGenerating) {
      postPet("idle", `${displayName} ready`);
    }
  }

  document.addEventListener("visibilitychange", syncFocusSkin);
  window.addEventListener("focus", syncFocusSkin);

  const observer = new MutationObserver(() => tick());
  observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true });
  setInterval(tick, 1200);
})();
