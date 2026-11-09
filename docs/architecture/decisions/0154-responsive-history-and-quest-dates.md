# ADR 0154: Responsive history views and quest dates

Status: accepted

Date: 2026-11-08

## Decision

The currency tracker uses the shared score-history shell, chart, help and detail layout. Elements exposes Score and Currency, with account selection inside Currency. This supersedes the separate Accounts surface in [ADR 0141](0141-currency-identity-and-account-ledgers.md); its currency identity, ledger arithmetic and atomic persistence contracts remain unchanged. Close is a neutral dismissal action.

Display aggregation never rewrites retained observations. Visible chart buckets depend on the selected domain and available width. Their open is the first before-value, close the last after-value, and high/low include every represented before/after value. Time buckets align to UTC; empty intervals are omitted. Zooming reveals finer buckets. Dense line/point views use the same bounded display observations. Selecting an aggregate shows its represented count and OHLC rather than pretending it is one transaction or match.

Dated ordered observations use time coordinates; undated or mixed legacy history keeps its ordinal axis. No dates are inferred for old rollups. Drag selects a range, wheel/pinch zooms, middle drag/two fingers pan, and Fit restores the complete domain. Y-axis limits and intervals use 1/2/5 multiples. Currency range inputs accept UTC dates or second-resolution timestamps; Until remains exclusive. The transaction list is newest first while charts and authoritative ledgers remain chronological. Only signed changes receive credit/debit colors; reason and origin text remain neutral and escaped.

Elements quest progress gains an optional `quest_times` dictionary keyed by existing quest ordinal. `unlocked_at` records when a quest becomes available; `completed_at` records its reward claim. The initial quest date is created with new collection state, and a claim atomically records completion and the next unlock alongside its existing reward transaction. Existing progression without these keys remains valid, and old dates remain explicitly unknown. No balances, claimed quest ordinals or save version are reset.

Elements information dialogs bound their content scroll region to the viewport, leaving the heading and dismissal visible. Active quests precede completed quests, with gold/green status colors. Existing quest requirements, rewards and ordering remain authoritative.

## Verification

`android_bugs` covers the shield zero display, dated and legacy quest persistence, responsive dialog containment, chart aggregation/range/tick invariants, currency order/color/escaping, single Currency navigation and radio footer geometry. `score_history`, `currency_accounts`, `audio` and the existing Elements reward/transaction checks cover shared consumers and persistence. Physical-device rendering remains separate from headless geometry and desktop rendering.
