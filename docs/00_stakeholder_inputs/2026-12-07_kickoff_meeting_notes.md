# Kick-off meeting notes – 07 Dec 2026, 11:00 IST

**Attendees:** Ananya Rao (Sales), Vikram Mehta (Finance), Sourav Das (Supply Chain), Fatima Khan (CRM), Ravi Iyer (IT), Analytics Team
**Purpose:** walk through the raw data before the team starts work.

## What IT shared (Ravi)
- **Orders** come from four regional systems. Each exports one file per month into its own folder.
  - North and West use the "standard" layout (comma-separated).
  - **South** runs an older ERP: different column names and order, and it writes amounts with thousand separators.
  - **East** exports from a Linux server: **semicolon-separated**, ISO dates.
- Each monthly export contains the month's orders **plus status updates for last month's orders** that changed (shipped → delivered, returned, cancelled, RTO). "If the same order line appears twice, the later file is the truth."
- Some exports were re-run, so you may see exact duplicate rows.
- QA sometimes places **test orders** (customer `TEST001`, store `QA-TEST`). They are not real sales.
- After the August 2025 software update, the **Pune store's billing terminal exported dates in US format (month/day/year)**. It was fixed before the February 2026 export.

## Finance (Vikram)
- Targets are in the Excel file under `reference/` – **in ₹ lakh**, one column per month.
- Net sales for target tracking = line value after discount, **excluding cancelled and RTO lines, minus refunds**. Shipping is not revenue for this purpose.
- "Discount is stored differently by region – I've seen 10%, 0.1 and 10 all meaning ten percent."
- Cost price is in the product catalogue. A few products had a price revision during the year, so the catalogue has two rows for them.

## CRM (Fatima)
- The customer master is a full export taken on **02 Jan 2026**. Everything that changed afterwards (new sign-ups and profile updates for Jan–Mar 2026) is in the **delta** file – the delta is newer, so it wins.
- "We know some customers registered twice with the same email or phone. We never cleaned that up."
- Guest checkouts have no customer ID.

## Supply chain (Sourav)
- The **returns log** comes from the warehouses and is the source of truth for returns. The order system does not always get updated to "Returned".
- RTO = "return to origin": the parcel came back undelivered (often refused COD orders).
- "I'm fairly sure the East has a damage-in-transit problem. Prove me right or wrong."

## Agreed next steps
- Phase 1: profile every source and log issues. Phase 2: load and clean in MySQL. Phase 3: analysis + dashboard. Phase 4: report, repository, walkthrough.
- Daily 15-minute stand-up at 16:00.
