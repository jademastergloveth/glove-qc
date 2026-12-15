# Glove QC report

Live app: https://glove-qc.vercel.app (Vercel deploys every push to `main`).

Web app for wet, dry and packing QC records, with PASS/HOLD by AQL and analysis by PO.

- `index.html`: the whole app. Supabase settings are in `QC_CONFIG` at the top (project URL and publishable key, which are safe to publish).
- `plan.json`: production plan and spec master (from the 2569 job types file).
- `history.json`: the 2,631 past dry QC lots from the MC2/MC3 Excel logs, used once by the admin "Import now" button.
- `database/`: SQL run in the Supabase project (tables, change history, access levels: viewer, inspector, supervisor, admin).

Hosted on Vercel; every push to `main` goes live.
