# IPL Auction Arena

A responsive private IPL-style mock auction web app built with React, Vite and Supabase.

## What is included

- Email/password accounts through Supabase Auth.
- Private rooms with shareable invite URL and room code.
- Admin-configurable mega/mini format, purse, team count, squad size, bid increment, timer, retention slots/prices and RTM allowance.
- Franchise selection and room participants.
- Live bid updates via Supabase Realtime.
- Atomic bid validation through Postgres RPC (ownership, purse, current player, increment, squad size and timer).
- Host hammer / unsold / next player / finish controls.
- Large player catalogue: import CSV files with 1,000+ records in batches, search/filter by role, capped status and domestic/overseas status.
- One-click import of a public historical IPL registry (771 unique players through 2025; internet connection required). Historical records are not automatically treated as current franchise squad members.
- Private team-owner shortlists: each franchise independently selects players, can submit once, and cannot see rival shortlists. The admin locks the combined union after every team submits; duplicate selections collapse to one player. Within each category, players selected by the most teams are queued first. Auction order is classification-wise (capped/uncapped role groups, then domestic/overseas/other).
- Franchise-locked retention desk: the admin can retain a player only for the exact franchise in the player's `previous_team` field; retention prices and slot usage are checked in the database.
- CSV template: `data/player-import-template.csv`. Add one row per player; use `previous_team` only for verified current squad ownership. Use `capped_status` values `Capped` or `Uncapped`; unknown values remain `Unknown`.
- Historical registry source: [IPL Career Dataset](https://github.com/amar08007/ipl-career-dataset), which reports 771 unique IPL players for 2008–2025. The app fetches the CSV from the public repository at import time. CSV imports are batched and support 1,000+ player rows. It estimates broad batting/bowling roles from career totals and labels capped status Unknown; verify these before using the records in a serious auction.
- Auction awards: most expensive buy, top squad count, biggest remaining purse and value-buy metric.
- Responsive dark premium interface.
- Demo mode when Supabase environment variables are absent (single-browser preview; not multiplayer).

## Run locally

1. Install Node.js 18+.
2. Extract the ZIP and open a terminal in this folder.
3. Run:

   ```bash
   npm install
   cp .env.example .env
   npm run dev
   ```

4. Open the local URL printed by Vite.

## Enable real online multiplayer

1. Create a project at https://supabase.com.
2. In Supabase → SQL Editor, run all of `supabase/schema.sql`.
3. In Project Settings → API, copy the Project URL and anon/public key.
4. Put them in `.env`:

   ```env
   VITE_SUPABASE_URL=https://YOUR-PROJECT.supabase.co
   VITE_SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
   ```

5. In Supabase Authentication → Providers, enable Email. For easy friend testing, configure email confirmation to suit your group. Do not disable security for a public production app.
6. Restart `npm run dev`. Create an account, create a room, copy the invitation URL and send it to friends. Friends must open the hosted site URL and sign in before joining.
7. Deploy the project to Vercel: import the Git repository, set the two `VITE_SUPABASE_*` environment variables, and deploy. Share the resulting Vercel URL with friends.

## Important deployment notes

- This repository contains the application and database setup, but it is not already hosted. The public link is created by deploying it to Vercel (or another static host) and connecting a Supabase project.
- Never put a Supabase `service_role` key in browser code. Only the anon/public key belongs in `VITE_SUPABASE_ANON_KEY`.
- Add your deployed domain to Supabase Auth → URL Configuration → Site URL and Redirect URLs.
- This is a fan-made mock-auction tool, not an official IPL/BCCI product. Player-role estimates in the historical registry are approximate; capped/uncapped status is deliberately marked Unknown unless supplied in your CSV. Verify current squads, eligibility, roles and retention lists before starting an auction.
- For roster-based retention, include exact current franchise assignment in `previous_team` (full franchise name or short code such as RCB/MI). Historical registry imports intentionally have no `previous_team` because past appearances do not prove current squad ownership.
- RTM and mega-to-mini carry-forward remain future implementation work; the current build includes their room settings but does not yet implement the complete RTM/season rollover workflow. The current live auction supports ordinary bids and host hammer.
- For a production launch, also add rate limits, stronger membership invitation tokens, automated timer-expiry worker, admin transfer, dispute handling, and security review of RLS/RPC functions.

## Main files

- `src/App.jsx` — app UI and client logic
- `src/style.css` — responsive visual design
- `supabase/schema.sql` — database, RLS policies and auction RPCs
- `.env.example` — required environment variables
