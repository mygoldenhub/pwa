import { createClient } from "@supabase/supabase-js";

const MAKE_SUPPLIERS_URL = "https://hook.eu1.make.com/yrm8c14xnrnbhratcp777h57jpcu5s38";

const CORS_HEADERS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "GET, POST, OPTIONS",
};

interface XeroContact {
  ContactID?: string;
  ContactStatus?: string;
  Name?: string;
  FirstName?: string;
  LastName?: string;
  EmailAddress?: string;
  BankAccountDetails?: string;
  Addresses?: unknown;
  Phones?: unknown;
  UpdatedDateUTC?: string;
  ContactGroups?: unknown;
  IsSupplier?: boolean;
  IsCustomer?: boolean;
  DefaultCurrency?: string;
  ContactPersons?: unknown;
  HasAttachments?: boolean;
  HasValidationErrors?: boolean;
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "content-type": "application/json" },
  });
}

function blankToNull(value: string | undefined): string | null {
  const text = value?.trim() ?? "";
  return text.length === 0 ? null : text;
}

function parseXeroDate(value: string | undefined): string | null {
  const text = value?.trim() ?? "";
  if (text.length === 0) return null;
  const match = text.match(/\/Date\((-?\d+)/);
  if (match) {
    const ms = Number(match[1]);
    if (!Number.isNaN(ms)) return new Date(ms).toISOString();
  }
  const parsed = new Date(text);
  return Number.isNaN(parsed.getTime()) ? null : parsed.toISOString();
}

function asArray(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

function contactsFromWebhook(payload: unknown): XeroContact[] {
  if (Array.isArray(payload)) return payload as XeroContact[];
  if (payload && typeof payload === "object" && "body" in payload) {
    const body = (payload as { body?: unknown }).body;
    if (Array.isArray(body)) return body as XeroContact[];
  }
  throw new Error("Make.com response did not contain a supplier list.");
}

function toRow(contact: XeroContact) {
  const contactId = contact.ContactID?.trim() ?? "";
  const name = contact.Name?.trim() ?? "";
  if (contactId.length === 0 || name.length === 0) return null;
  return {
    contact_id: contactId,
    contact_status: blankToNull(contact.ContactStatus),
    name,
    first_name: blankToNull(contact.FirstName),
    last_name: blankToNull(contact.LastName),
    email_address: blankToNull(contact.EmailAddress),
    bank_account_details: blankToNull(contact.BankAccountDetails),
    addresses: asArray(contact.Addresses),
    phones: asArray(contact.Phones),
    updated_date_utc: parseXeroDate(contact.UpdatedDateUTC),
    contact_groups: asArray(contact.ContactGroups),
    is_supplier: contact.IsSupplier ?? false,
    is_customer: contact.IsCustomer ?? false,
    default_currency: blankToNull(contact.DefaultCurrency),
    contact_persons: asArray(contact.ContactPersons),
    has_attachments: contact.HasAttachments ?? false,
    has_validation_errors: contact.HasValidationErrors ?? false,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  try {
    const webhookResponse = await fetch(MAKE_SUPPLIERS_URL, {
      method: "GET",
      headers: { "cache-control": "no-cache", accept: "application/json" },
    });
    if (!webhookResponse.ok) {
      throw new Error(`Failed to fetch suppliers: ${webhookResponse.status}`);
    }

    const webhookText = await webhookResponse.text();
    let payload: unknown;
    try {
      payload = JSON.parse(webhookText);
    } catch {
      throw new Error(`Make.com did not return JSON (got: "${webhookText.slice(0, 200)}").`);
    }

    const contacts = contactsFromWebhook(payload);
    const byId = new Map<string, NonNullable<ReturnType<typeof toRow>>>();
    for (const contact of contacts) {
      const row = toRow(contact);
      if (row) byId.set(row.contact_id, row);
    }
    const rows = [...byId.values()];
    if (rows.length === 0) {
      throw new Error("Supplier list was empty, so existing suppliers were kept.");
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!supabaseUrl || !serviceRoleKey) {
      throw new Error("Missing SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY env vars");
    }

    const supabase = createClient(supabaseUrl, serviceRoleKey);
    const { data, error } = await supabase.rpc("replace_xero_suppliers", { contacts: rows });
    if (error) throw error;

    return jsonResponse({ success: true, replaced: data ?? rows.length });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
