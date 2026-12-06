// Supabase Edge Function: expiry-alerts
// Runs daily (pg_cron) and emails each pharmacy's managers a digest of lots
// that are expired or nearing expiry. Each lot is emailed once per threshold
// (90 / 30 / 7 days / expired), tracked in the expiry_alert_log table.
//
// Secrets needed:  RESEND_API_KEY, ALERT_FROM_EMAIL, CRON_SECRET
// (SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY")!;
const FROM = Deno.env.get("ALERT_FROM_EMAIL") ?? "MediScan <alerts@mediscan.space>";
const CRON_SECRET = Deno.env.get("CRON_SECRET")!;
const APP_URL = "https://app.mediscan.space";

type Bucket = "expired" | "7" | "30" | "90";

// Only alert about lots that expired recently. Lots that expired longer ago
// than this (e.g. old stock that was restored from Archived) are not emailed;
// they are still shown as Expired inside the app.
const EXPIRED_WINDOW_DAYS = 7;

const BUCKET_LABEL: Record<Bucket, string> = {
  expired: "Expired",
  "7": "Expires within 7 days",
  "30": "Expires within 30 days",
  "90": "Expires within 90 days",
};
const BUCKET_COLOR: Record<Bucket, string> = {
  expired: "#dc2626",
  "7": "#ea580c",
  "30": "#f59e0b",
  "90": "#ca8a04",
};
const BUCKET_ORDER: Bucket[] = ["expired", "7", "30", "90"];

function bucketFor(days: number): Bucket | null {
  if (days < 0) return "expired";
  if (days <= 7) return "7";
  if (days <= 30) return "30";
  if (days <= 90) return "90";
  return null;
}

function esc(s: string) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

async function getManagerEmails(pharmacyId: string): Promise<string[]> {
  // Managers = rows in the `admins` table for this pharmacy.
  const { data, error } = await supabase
    .from("admins")
    .select("email")
    .eq("pharmacy_id", pharmacyId);
  if (error) throw error;

  return [...new Set((data ?? []).map((a: any) => a.email as string).filter(Boolean))];
}

type Row = {
  batchId: string;
  name: string;
  barcode: string | null;
  lot: string;
  expiry: string;
  qty: number;
  days: number;
  bucket: Bucket;
};

async function getPharmacyName(pharmacyId: string): Promise<string> {
  const { data } = await supabase
    .from("pharmacies")
    .select("name")
    .eq("id", pharmacyId)
    .maybeSingle();
  return String((data as any)?.name ?? "").trim();
}

function buildEmail(rows: Row[], pharmacyName: string) {
  const sections = BUCKET_ORDER.map((b) => {
    const list = rows.filter((r) => r.bucket === b);
    if (list.length === 0) return "";
    const trs = list
      .sort((a, c) => a.days - c.days)
      .map((r) => {
        const when = r.days < 0
          ? `${Math.abs(r.days)} day(s) ago`
          : r.days === 0
          ? "today"
          : `in ${r.days} day(s)`;
        const lot = r.lot.startsWith("NO-LOT-") ? "No lot no." : r.lot;
        return `<tr>
          <td style="padding:8px;border-bottom:1px solid #eee">${esc(r.name)}${
          r.barcode ? `<br><span style="color:#888;font-size:12px">${esc(r.barcode)}</span>` : ""
        }</td>
          <td style="padding:8px;border-bottom:1px solid #eee">${esc(lot)}</td>
          <td style="padding:8px;border-bottom:1px solid #eee">${esc(r.expiry)} (${when})</td>
          <td style="padding:8px;border-bottom:1px solid #eee;text-align:right">${r.qty}</td>
        </tr>`;
      })
      .join("");
    return `<h3 style="margin:24px 0 8px;color:${BUCKET_COLOR[b]}">${BUCKET_LABEL[b]} (${list.length})</h3>
      <table style="width:100%;border-collapse:collapse;font-size:14px">
        <tr style="text-align:left;color:#666">
          <th style="padding:8px">Product</th><th style="padding:8px">Lot</th>
          <th style="padding:8px">Expiry</th><th style="padding:8px;text-align:right">Qty</th>
        </tr>${trs}
      </table>`;
  }).join("");

  const expiredCount = rows.filter((r) => r.bucket === "expired").length;
  const nearingCount = rows.length - expiredCount;
  const parts: string[] = [];
  if (expiredCount > 0) parts.push(`${expiredCount} expired`);
  if (nearingCount > 0) parts.push(`${nearingCount} nearing expiry`);
  const subject = `MediScan Expiry Alert${pharmacyName ? ` – ${pharmacyName}` : ""}: ${parts.join(", ")}`;

  const html = `<div style="font-family:Arial,sans-serif;max-width:640px;margin:auto;color:#222">
    <h2 style="color:#2563eb;margin-bottom:4px">MediScan Expiry Alert</h2>
    ${pharmacyName ? `<div style="font-size:16px;font-weight:bold;margin-bottom:8px">${esc(pharmacyName)}</div>` : ""}
    <p style="margin-top:0;color:#555">These lots are newly expired or have crossed an expiry threshold.</p>
    ${sections}
    <p style="margin-top:28px"><a href="${APP_URL}" style="background:#2563eb;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">Open MediScan</a></p>
    <p style="color:#555;font-size:13px">A CSV copy of this list is attached for printing or filing.</p>
    <p style="color:#999;font-size:12px">You receive this because you are a manager. Each lot is reported once per threshold.</p>
  </div>`;

  return { subject, html };
}

function csvCell(v: unknown) {
  const s = String(v ?? "");
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

function buildCsv(rows: Row[], _pharmacyName: string) {
  const header = [
    "Barcode", "Product", "Lot No.", "Status",
    "Expiry Date", "Days Remaining", "Qty",
  ];
  const lines: string[] = [];

  // Status order: expired first. Within a status, lots of the same product
  // are listed together under one product row (most urgent product first).
  for (const bucket of BUCKET_ORDER) {
    const groups = new Map<string, Row[]>();
    for (const r of rows.filter((x) => x.bucket === bucket)) {
      const key = `${r.barcode ?? ""}|${r.name}`;
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key)!.push(r);
    }

    const ordered = [...groups.values()]
      .map((g) => g.sort((a, b) => a.days - b.days))
      .sort((a, b) => a[0].days - b[0].days);

    for (const g of ordered) {
      g.forEach((r, i) => {
        lines.push(
          [
            i === 0 ? (r.barcode ?? "") : "",
            i === 0 ? r.name : "",
            r.lot.startsWith("NO-LOT-") ? "" : r.lot,
            BUCKET_LABEL[bucket],
            r.expiry,
            r.days,
            r.qty,
          ].map(csvCell).join(","),
        );
      });
    }
  }
  // BOM so Excel opens it with correct encoding
  return "﻿" + [header.join(","), ...lines].join("\r\n");
}

function toBase64(text: string) {
  const bytes = new TextEncoder().encode(text);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

async function sendEmail(
  to: string[],
  subject: string,
  html: string,
  attachments: { filename: string; content: string }[] = [],
) {
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${RESEND_API_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ from: FROM, to, subject, html, attachments }),
  });
  if (!res.ok) throw new Error(`Resend ${res.status}: ${await res.text()}`);
}

Deno.serve(async (req) => {
  if (req.headers.get("x-cron-secret") !== CRON_SECRET) {
    return new Response("Unauthorized", { status: 401 });
  }

  try {
    const dryRun = new URL(req.url).searchParams.get("dry") === "1";

    const today = new Date();
    today.setUTCHours(0, 0, 0, 0);
    const cutoff = new Date(today.getTime() + 90 * 86400000)
      .toISOString()
      .slice(0, 10);

    // Active lots expiring within 90 days (or already expired).
    const { data: batches, error } = await supabase
      .from("batches")
      .select("id, pharmacy_id, lot_number, expiry_date, quantity, products(name, barcode)")
      .is("removed_at", null)
      .gt("quantity", 0)
      .lte("expiry_date", cutoff);
    if (error) throw error;

    const candidates: (Row & { pharmacyId: string })[] = [];
    for (const b of batches ?? []) {
      const exp = new Date(String(b.expiry_date).slice(0, 10) + "T00:00:00Z");
      if (isNaN(exp.getTime())) continue;
      const days = Math.round((exp.getTime() - today.getTime()) / 86400000);
      const bucket = bucketFor(days);
      if (!bucket) continue;
      if (bucket === "expired" && days < -EXPIRED_WINDOW_DAYS) continue;
      const prod = (b as any).products;
      candidates.push({
        pharmacyId: b.pharmacy_id,
        batchId: b.id,
        name: prod?.name ?? "Product",
        barcode: prod?.barcode ?? null,
        lot: b.lot_number ?? "",
        expiry: String(b.expiry_date).slice(0, 10),
        qty: b.quantity,
        days,
        bucket,
      });
    }

    // Drop lots already alerted at this threshold.
    const ids = candidates.map((c) => c.batchId);
    const alreadySent = new Set<string>();
    if (ids.length > 0) {
      const { data: logged, error: logErr } = await supabase
        .from("expiry_alert_log")
        .select("batch_id, threshold")
        .in("batch_id", ids);
      if (logErr) throw logErr;
      for (const l of logged ?? []) alreadySent.add(`${l.batch_id}:${l.threshold}`);
    }
    const fresh = candidates.filter((c) => !alreadySent.has(`${c.batchId}:${c.bucket}`));

    // Group by pharmacy and send one digest each.
    const byPharmacy = new Map<string, typeof fresh>();
    for (const c of fresh) {
      if (!byPharmacy.has(c.pharmacyId)) byPharmacy.set(c.pharmacyId, []);
      byPharmacy.get(c.pharmacyId)!.push(c);
    }

    const summary: Record<string, unknown>[] = [];
    for (const [pharmacyId, rows] of byPharmacy) {
      const emails = await getManagerEmails(pharmacyId);
      if (emails.length === 0) {
        summary.push({ pharmacyId, lots: rows.length, skipped: "no manager emails" });
        continue;
      }
      if (dryRun) {
        summary.push({
          pharmacyId,
          pharmacy: await getPharmacyName(pharmacyId),
          lots: rows.length,
          would_send_to: emails,
        });
        continue;
      }

      const pharmacyName = await getPharmacyName(pharmacyId);
      const { subject, html } = buildEmail(rows, pharmacyName);
      const dateStr = new Date().toISOString().slice(0, 10);
      const csv = {
        filename: `${
          (pharmacyName || "MediScan")
            .replace(/[^\p{L}\p{N}]+/gu, "-")
            .replace(/^-+|-+$/g, "") || "MediScan"
        }-expiry-alert-${dateStr}.csv`,
        content: toBase64(buildCsv(rows, pharmacyName)),
      };
      await sendEmail(emails, subject, html, [csv]);

      const { error: insErr } = await supabase.from("expiry_alert_log").insert(
        rows.map((r) => ({
          batch_id: r.batchId,
          pharmacy_id: pharmacyId,
          threshold: r.bucket,
        })),
      );
      if (insErr) throw insErr;

      summary.push({ pharmacyId, lots: rows.length, sent_to: emails });
    }

    return new Response(JSON.stringify({ ok: true, dryRun, summary }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    console.error(e);
    return new Response(JSON.stringify({ ok: false, error: String(e) }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});