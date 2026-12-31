export default {
  async fetch(request, env, ctx) {
    const corsHeaders = {
      "Access-Control-Allow-Origin": env.ALLOWED_ORIGIN || "*",
      "Access-Control-Allow-Methods": "GET, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, X-Proxy-Key",
    };

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }

    if (env.PROXY_KEY && request.headers.get("X-Proxy-Key") !== env.PROXY_KEY) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const url = new URL(request.url);
    if (url.pathname !== "/api/quotes") {
      return new Response(JSON.stringify({ error: "Not found" }), {
        status: 404,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const rawItems = (url.searchParams.get("items") || "")
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean)
      .slice(0, 30);

    const cache = caches.default;
    const cacheKey = new Request(url.toString(), request);
    const cached = await cache.match(cacheKey);
    if (cached) {
      const res = new Response(cached.body, cached);
      Object.entries(corsHeaders).forEach(([k, v]) => res.headers.set(k, v));
      res.headers.set("X-Cache", "HIT");
      return res;
    }

    const quotes = {};
    const cryptoIds = [];
    const yahooSymbols = [];

    for (const item of rawItems) {
      const [assetClass, symbol] = item.split(":");
      if (!assetClass || !symbol) continue;
      if (assetClass === "crypto") cryptoIds.push(symbol.toLowerCase());
      else yahooSymbols.push({ assetClass, symbol });
    }

    let usdThb = 34.0;
    try {
      const fxRes = await fetch(
        "https://query1.finance.yahoo.com/v8/finance/chart/THB=X?interval=1d&range=1d",
        { headers: { "User-Agent": "Mozilla/5.0" } }
      );
      if (fxRes.ok) {
        const fxJson = await fxRes.json();
        const rate = fxJson?.chart?.result?.[0]?.meta?.regularMarketPrice;
        if (typeof rate === "number" && rate > 0) usdThb = rate;
      }
    } catch (_) {}

    if (cryptoIds.length > 0) {
      try {
        const cgUrl = `https://api.coingecko.com/api/v3/simple/price?ids=${encodeURIComponent(
          cryptoIds.join(",")
        )}&vs_currencies=usd,thb`;
        const cgRes = await fetch(cgUrl, { headers: { Accept: "application/json" } });
        if (cgRes.ok) {
          const cgJson = await cgRes.json();
          for (const id of cryptoIds) {
            const entry = cgJson[id];
            if (entry) {
              quotes[`crypto:${id}`] = {
                symbol: id,
                assetClass: "crypto",
                price: entry.usd ?? entry.thb ?? 0,
                currency: entry.usd != null ? "USD" : "THB",
                priceThb: entry.thb ?? (entry.usd || 0) * usdThb,
                source: "coingecko",
              };
            }
          }
        }
      } catch (_) {}
    }

    await Promise.all(
      yahooSymbols.map(async ({ assetClass, symbol }) => {
        try {
          const yUrl = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(
            symbol
          )}?interval=1d&range=1d`;
          const yRes = await fetch(yUrl, { headers: { "User-Agent": "Mozilla/5.0" } });
          if (!yRes.ok) return;
          const yJson = await yRes.json();
          const meta = yJson?.chart?.result?.[0]?.meta;
          const price = meta?.regularMarketPrice;
          if (typeof price !== "number" || price <= 0) return;
          const currency = meta?.currency || (symbol.endsWith(".BK") ? "THB" : "USD");
          quotes[`${assetClass}:${symbol}`] = {
            symbol,
            assetClass,
            price,
            currency,
            priceThb: currency === "THB" ? price : price * usdThb,
            source: "yahoo-proxy",
          };
        } catch (_) {}
      })
    );

    const response = new Response(
      JSON.stringify({ fetchedAt: new Date().toISOString(), usdThb, quotes }),
      {
        status: 200,
        headers: {
          ...corsHeaders,
          "Content-Type": "application/json",
          "Cache-Control": "public, max-age=900",
          "X-Cache": "MISS",
        },
      }
    );

    ctx.waitUntil(cache.put(cacheKey, response.clone()));
    return response;
  },
};
