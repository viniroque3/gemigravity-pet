(() => {
  const PET_STATE_URL = "http://127.0.0.1:23334/state";
  const host = location.hostname;
  const provider = host.includes("claude.ai") ? "claude" : "chatgpt";

  let lastState = "";
  let wasGenerating = false;

  function cleanTitle() {
    const raw = (document.title || "")
      .replace(/\s*[-–|]\s*(ChatGPT|Claude).*$/i, "")
      .replace(/^(ChatGPT|Claude)\s*[-–|:]?\s*/i, "")
      .trim();
    if (!raw || raw.toLowerCase() === "new chat") return "";
    return raw.length > 44 ? raw.slice(0, 44).trim() + "…" : raw;
  }

  function isGeneratingNow() {
    if (provider === "chatgpt") {
      return Boolean(
        document.querySelector('button[data-testid="stop-button"]') ||
        document.querySelector('button[aria-label*="Stop generating" i]') ||
        document.querySelector('button[aria-label*="Stop streaming" i]')
      );
    }
    return Boolean(
      document.querySelector('button[aria-label*="Stop Response" i]') ||
      document.querySelector('button[aria-label*="Stop generating" i]') ||
      document.querySelector('[data-is-streaming="true"]')
    );
  }

  function isSearchingNow() {
    const indicators = document.querySelectorAll('[data-testid*="search" i], [aria-label*="Searching" i]');
    return indicators.length > 0 && isGeneratingNow();
  }

  function postPet(state, label) {
    const key = `${state}:${label}`;
    if (key === lastState) return;
    lastState = key;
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
      if (isSearchingNow()) {
        postPet("searching", provider === "claude" ? "Claude searching..." : "ChatGPT searching...");
      } else {
        postPet("working", provider === "claude" ? "Claude writing..." : "ChatGPT writing...");
      }
    } else if (wasGenerating) {
      wasGenerating = false;
      const title = cleanTitle();
      const label = title ? `Finished: ${title}` : (provider === "claude" ? "Claude finished!" : "ChatGPT finished!");
      postPet("happy", label);
    }
  }

  const observer = new MutationObserver(() => tick());
  observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true });
  setInterval(tick, 1200);
})();
