(async function deleteAllThreadsFast() {
  const KEEP_ID = "KSwVa9aVL9LmwN4Pob6y0QY";
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const skippedIds = new Set([KEEP_ID]);
  let deleted = 0;

  // Extract auth tokens from existing page requests
  function getAuthParams() {
    // Get the authuser from URL
    const authuser = new URLSearchParams(window.location.search).get("authuser") || "0";
    
    // Try to get the at token from meta or cookie
    const atMeta = document.querySelector('meta[name="google-requiredcsrftoken"]') ||
                   document.querySelector('[name="csrf-token"]');
    const at = atMeta?.content || 
               document.cookie.match(/SAPISID=([^;]+)/)?.[1] || 
               "";

    return { authuser, at };
  }

  async function deleteThread(threadId) {
    const { authuser } = getAuthParams();
    
    // Try the WIZ/batchexecute endpoint Google AI uses internally
    const baseUrl = `https://www.google.com/search`;
    
    // Build form data mimicking what the UI sends
    const params = new URLSearchParams({
      authuser,
      udm: "50",
    });

    // The internal RPC call Google uses for thread deletion
    const rpcBody = JSON.stringify([
      [["ClDeleteConversationMutation", JSON.stringify({
        conversationId: threadId
      }), null, "generic"]]
    ]);

    try {
      const res = await fetch(`${baseUrl}?${params}`, {
        method: "POST",
        credentials: "include",
        headers: {
          "Content-Type": "application/x-www-form-urlencoded",
          "X-Same-Domain": "1",
        },
        body: new URLSearchParams({
          "f.req": rpcBody,
          at: document.querySelector('input[name="iflsig"]')?.value || ""
        })
      });
      return res.ok;
    } catch (e) {
      return false;
    }
  }

  // Collect all thread IDs from the DOM first
  function getAllThreadIds() {
    return Array.from(document.querySelectorAll('button.qqMZif[data-thread-id]'))
      .map(btn => btn.dataset.threadId)
      .filter(id => id && !skippedIds.has(id));
  }

  function getScroller() {
    const listRoot = document.querySelector('div.BqVL3e[data-xid="threads-list-root"]');
    let el = listRoot?.parentElement;
    while (el && el !== document.body) {
      const cs = getComputedStyle(el);
      if (/(auto|scroll|overlay)/.test(cs.overflowY) && el.scrollHeight > el.clientHeight + 4) return el;
      el = el.parentElement;
    }
    return document.querySelector('.oYX2C') || document.documentElement;
  }

  // Scroll to collect all thread IDs first
  async function collectAllIds() {
    const ids = new Set();
    const scroller = getScroller();
    let lastCount = 0;
    let stale = 0;

    console.log("📋 Collecting all thread IDs...");
    while (true) {
      getAllThreadIds().forEach(id => ids.add(id));
      
      if (ids.size === lastCount) {
        stale++;
        if (stale >= 3) break;
      } else {
        stale = 0;
        lastCount = ids.size;
      }

      const canScroll = scroller.scrollTop + scroller.clientHeight < scroller.scrollHeight - 10;
      if (!canScroll && stale >= 2) break;
      
      scroller.scrollTop += scroller.clientHeight;
      await sleep(600);
    }

    console.log(`📋 Found ${ids.size} threads to delete.`);
    return [...ids];
  }

  // ---- MAIN: use UI but fast (no confirm dialog wait) ----
  // Since direct API isn't straightforward, do UI clicks but FAST
  // by removing the confirm dialog requirement using a MutationObserver

  const style = document.createElement("style");
  style.textContent = `
    button.fMed7 { opacity: 1 !important; visibility: visible !important; display: flex !important; pointer-events: auto !important; }
    div.MW5ipb  { opacity: 1 !important; visibility: visible !important; }
    div.zIRyqe  { opacity: 1 !important; visibility: visible !important; }
  `;
  document.head.appendChild(style);

  // Auto-click confirm dialogs as soon as they appear
  const observer = new MutationObserver(() => {
    const dialogs = Array.from(document.querySelectorAll('[role="dialog"], [aria-modal="true"]'));
    for (const dialog of dialogs) {
      const confirmBtn = Array.from(dialog.querySelectorAll('button, [role="button"]')).find(btn => {
        const t = (btn.innerText || btn.textContent || btn.getAttribute("aria-label") || "").trim();
        return /^(delete|delete thread|confirm|yes)$/i.test(t);
      });
      if (confirmBtn) {
        confirmBtn.click();
        deleted++;
      }
    }
  });

  observer.observe(document.body, { childList: true, subtree: true });

  const isVisible = (el) => {
    if (!el) return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  };

  async function waitFor(fn, timeoutMs = 2000, stepMs = 30) {
    const t0 = performance.now();
    while (performance.now() - t0 < timeoutMs) {
      const res = fn();
      if (res) return res;
      await sleep(stepMs);
    }
    return null;
  }

  async function pressEscape() {
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", code: "Escape", keyCode: 27, bubbles: true }));
    await sleep(150);
  }

  function robustClick(el) {
    el.focus();
    el.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, cancelable: true }));
    el.dispatchEvent(new MouseEvent("mousedown",  { bubbles: true, cancelable: true }));
    el.dispatchEvent(new MouseEvent("mouseup",    { bubbles: true, cancelable: true }));
    el.dispatchEvent(new MouseEvent("click",      { bubbles: true, cancelable: true }));
    el.click();
  }

  function findDeleteMenuItem() {
    const wrapper = document.querySelector('div[data-id="deleteButton"]');
    if (wrapper) return wrapper.querySelector('button') || null;
    const direct = document.querySelector('button.w7Y0zd[role="menuitem"]');
    if (direct && isVisible(direct)) return direct;
    return Array.from(document.querySelectorAll('[role="menuitem"]')).find(el =>
      isVisible(el) && /^delete/i.test((el.innerText || el.textContent || "").trim())
    ) || null;
  }

  console.log("🚀 Starting fast deletion. Keeping:", KEEP_ID);
  let staleCount = 0;

  while (true) {
    const allBtns = Array.from(document.querySelectorAll('button.qqMZif[data-thread-id]'));
    const target = allBtns.find(btn => !skippedIds.has(btn.dataset.threadId));

    if (!target) {
      const scroller = getScroller();
      if (scroller.scrollTop + scroller.clientHeight < scroller.scrollHeight - 10) {
        scroller.scrollTop += scroller.clientHeight * 0.8;
        await sleep(600);
        staleCount = 0;
        continue;
      }
      if (staleCount < 3) {
        scroller.scrollTop = 0;
        await sleep(600);
        staleCount++;
        continue;
      }
      break;
    }

    staleCount = 0;
    const threadId = target.dataset.threadId;
    const listItem = target.closest('div.j8c53[role="listitem"]');
    const title = (listItem?.querySelector(".Se0jFd")?.textContent || threadId).trim().slice(0, 60);

    target.scrollIntoView({ block: "nearest" });
    await sleep(100);

    const moreBtn = (
      document.querySelector(`#actions-button-${CSS.escape(threadId)} button.fMed7`) ||
      listItem?.querySelector("button.fMed7")
    );

    if (!moreBtn) {
      skippedIds.add(threadId);
      continue;
    }

    robustClick(moreBtn);
    await sleep(300); // shorter wait

    const deleteItem = await waitFor(findDeleteMenuItem, 1500, 30);
    if (!deleteItem) {
      await pressEscape();
      skippedIds.add(threadId);
      continue;
    }

    // MutationObserver auto-clicks confirm — so just click delete and move on
    robustClick(deleteItem);
    console.log(`🗑️ [${deleted}] "${title}"`);
    await sleep(400); // shorter — observer handles confirm instantly
  }

  observer.disconnect();
  console.log(`✅ Done! Deleted ${deleted} thread(s). Kept: ${KEEP_ID}`);
})();