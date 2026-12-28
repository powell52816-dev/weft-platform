import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json; charset=utf-8" },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "POST required" }, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization) return json({ error: "Sign in required" }, 401);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  let publishableKey = Deno.env.get("SUPABASE_ANON_KEY");
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
    publishableKey = keys.default ?? publishableKey;
  } catch { /* legacy anon key remains a safe, RLS-bound fallback */ }
  const openAiKey = Deno.env.get("OPENAI_API_KEY");
  if (!supabaseUrl || !publishableKey) return json({ error: "Supabase function is not configured" }, 500);
  if (!openAiKey) return json({ error: "AI matching is not configured yet" }, 503);

  const supabase = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userResult, error: userError } = await supabase.auth.getUser();
  const user = userResult?.user;
  if (userError || !user) return json({ error: "Valid user session required" }, 401);
  const { data: member, error: memberError } = await supabase.from("pilot_members")
    .select("role,company_name,active").eq("user_id", user.id).maybeSingle();
  if (memberError || !member?.active || !["buyer", "supplier"].includes(member.role)) {
    return json({ error: "Approved buyer or supplier account required" }, 403);
  }

  let body: { task?: string; consented?: boolean; language?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid request" }, 400); }
  if (body.task !== "match" || body.consented !== true) {
    return json({ error: "AI matching requires a matching task and explicit consent" }, 400);
  }

  let context: Record<string, unknown>;
  type MatchRow = Record<string, unknown>;
  const normalize = (value: unknown) => String(value ?? "").toLowerCase().normalize("NFKD").replace(/[^a-z0-9\u4e00-\u9fff]+/g, " ").trim();
  const tokens = (value: unknown) => new Set(normalize(value).split(/\s+/).filter((word) => word.length > 1));
  // Keep the AI focused on plausible candidates while retaining softer near-matches
  // that can reveal useful material or category substitutions.
  const buildCandidates = (demandRows: MatchRow[], supplyRows: MatchRow[]) => {
    const scored: Array<{ demand: MatchRow; supply: MatchRow; prefilter_score: number; signals: string[] }> = [];
    for (const demand of demandRows) for (const supply of supplyRows) {
      const demandCategory = normalize(demand.category);
      const supplyCategory = normalize(supply.category);
      const categoryExact = !!demandCategory && demandCategory === supplyCategory;
      const categoryRelated = !!demandCategory && !!supplyCategory && (demandCategory.includes(supplyCategory) || supplyCategory.includes(demandCategory));
      const demandWords = tokens(`${demand.title} ${demand.description} ${demand.material_spec}`);
      const supplyWords = tokens(`${supply.title} ${supply.description} ${supply.material_spec}`);
      const overlap = [...demandWords].filter((word) => supplyWords.has(word)).length;
      const quantity = Number(demand.target_quantity || 0);
      const moq = Number(supply.moq_quantity || 0);
      const qtyFit = quantity > 0 && moq > 0 && quantity >= moq;
      const sameCurrency = !!demand.currency && demand.currency === supply.currency;
      const signals: string[] = [];
      let score = 0;
      if (categoryExact) { score += 50; signals.push("category_exact"); }
      else if (categoryRelated) { score += 30; signals.push("category_related"); }
      score += Math.min(overlap * 5, 25);
      if (overlap) signals.push("specification_terms_overlap");
      if (qtyFit) { score += 15; signals.push("quantity_meets_moq"); }
      else if (quantity > 0 && moq > 0 && quantity < moq) signals.push("quantity_below_moq");
      if (sameCurrency) { score += 10; signals.push("same_currency"); }
      scored.push({ demand, supply, prefilter_score: score, signals });
    }
    return scored.sort((a, b) => b.prefilter_score - a.prefilter_score).slice(0, 40);
  };
  const priceBand = (amount: number | null, currency: string) => {
    if (amount === null || amount === undefined) return "not provided";
    const band = amount <= 5 ? "0–5" : amount <= 10 ? "5–10" : amount <= 20 ? "10–20" : "20+";
    return `${currency} ${band} per piece`;
  };
  const anonymizeDemand = (row: Record<string, unknown>) => {
    const { target_price_amount, ...safe } = row;
    return { ...safe, target_price_band: priceBand(target_price_amount as number | null, String(row.currency ?? "")) };
  };
  const anonymizeSupply = (row: Record<string, unknown>) => {
    const { price_amount, ...safe } = row;
    return { ...safe, price_band: priceBand(price_amount as number | null, String(row.currency ?? "")) };
  };
  if (member.role === "buyer") {
    const [{ data: demands, error: demandError }, { data: supply, error: supplyError }] = await Promise.all([
      supabase.from("pilot_demand_posts").select("id,title,category,description,material_spec,target_quantity,target_date,target_price_amount,currency,destination,status")
        .eq("buyer_id", user.id).eq("status", "open").order("created_at", { ascending: false }).limit(20),
      supabase.from("pilot_supply_products").select("id,title,category,description,material_spec,price_amount,currency,moq_quantity,lead_days,reorder_days,monthly_capacity")
        .eq("status", "published").limit(60),
    ]);
    if (demandError || supplyError) return json({ error: "Could not read the approved marketplace data" }, 500);
    context = { side: "buyer", candidates: buildCandidates(demands ?? [], supply ?? []).map((pair) => ({
      demand: anonymizeDemand(pair.demand), supply: anonymizeSupply(pair.supply),
      prefilter_score: pair.prefilter_score, prefilter_signals: pair.signals,
    })) };
  } else {
    const [{ data: demands, error: demandError }, { data: supply, error: supplyError }] = await Promise.all([
      supabase.from("pilot_demand_posts").select("id,title,category,description,material_spec,target_quantity,target_date,target_price_amount,currency,destination")
        .eq("status", "open").order("created_at", { ascending: false }).limit(60),
      supabase.from("pilot_supply_products").select("id,title,category,description,material_spec,price_amount,currency,moq_quantity,lead_days,reorder_days,monthly_capacity")
        .eq("supplier_user_id", user.id).eq("status", "published").limit(20),
    ]);
    if (demandError || supplyError) return json({ error: "Could not read the approved marketplace data" }, 500);
    context = { side: "supplier", candidates: buildCandidates(demands ?? [], supply ?? []).map((pair) => ({
      demand: anonymizeDemand(pair.demand), supply: anonymizeSupply(pair.supply),
      prefilter_score: pair.prefilter_score, prefilter_signals: pair.signals,
    })) };
  }

  const model = Deno.env.get("WEFT_OPENAI_MODEL") || "gpt-6.3-astra";
  const requestedLanguage = body.language === "zh" ? "Simplified Chinese" : body.language === "de" ? "German" : "English";
  const prompt = `You are WEFTLINE's B2B apparel sourcing analyst. Analyze only the supplied candidate pairs. Rank opportunities for a small first order that can scale into fast repeat orders. Score each using: category and material/spec fit (30%), target quantity versus MOQ (20%), price-band comparability (15%), production timing (15%), repeat-order readiness (15%), and completeness of the information (5%). Treat this as a prioritization score, not a probability or guarantee. Currency mismatch means prices are not directly comparable; never convert currency or infer delivery terms. Explain what data supports each score and what is missing. Identify near-matches worth checking, but never claim an unsupported substitution is feasible. Suggest practical buyer/supplier questions, a low-risk first-order step, and a reorder plan only when the supplied lead/reorder/capacity data supports it. Do not invent certifications, capacity, prices, lead times, references, or customer history. Never expose or guess company/person identity. Use only candidate IDs as opaque references. Return concise JSON with: summary (string), matches (array with demand_id, supply_id, fit_score_0_to_100, why, risks (array), next_questions (array), quick_repeat_path), expansion_ideas (array), commercial_checks (array). Return no IDs that are not in the supplied candidates. Write all user-facing text in ${requestedLanguage}.\n\nMARKET DATA:\n${JSON.stringify(context)}`;

  try {
    const aiResponse = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers: { Authorization: `Bearer ${openAiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ model, input: prompt, max_output_tokens: 1200 }),
      signal: AbortSignal.timeout(45000),
    });
    const payload = await aiResponse.json();
    if (!aiResponse.ok) return json({ error: "AI provider request failed", provider_status: aiResponse.status }, 502);
    const text = (payload.output ?? []).flatMap((item: { content?: Array<{ type?: string; text?: string }> }) => item.content ?? [])
      .filter((item: { type?: string }) => item.type === "output_text")
      .map((item: { text?: string }) => item.text ?? "").join("\n");
    if (!text) return json({ error: "AI returned no matching analysis" }, 502);
    return json({ text });
  } catch {
    return json({ error: "AI matching request timed out or could not connect" }, 502);
  }
});

