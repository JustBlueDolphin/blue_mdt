# Plea deals and suspect processing

**Made with AI** for the MDT’s plea settings, charge editor and tests.

In **People settings → Plea deals**, add a deal, set the jail and fine multipliers and save. The first new row suggests **Guilty plea** with 0.8× jail and 0.5× fine. A 20-month, $1,000 sentence becomes 16 months and $500. Disable or remove a deal to stop offering it. Saved sentences retain the original name, rates, officer, notes, charge roles and amounts.

New installations have no deals, 1× role rates and zero parole. The optional multipliers for each felony, misdemeanor and infraction range from 0 to 1 with up to two decimal places. Principal always uses 1×. Accomplice and accessory scale the fine and jail months for the whole charge row, including its count. Each result rounds down. A manual fine or jail term can only lower that amount. Parole defaults to the configured share of the resulting jail months, before a plea or reduction.

On a report, choose **Record sentence** for the suspect. Select each role, use **Edit terms** if needed, choose a deal and review the totals. **Mark as processed** creates the citizen’s sentence once. The citizen profile’s **Record sentence** form uses the same calculation. The report retains its penal-code amounts. A deal multiplies the adjusted totals once, rounding down to whole dollars and months. A 0–50% reduction cannot be combined with a deal, a non-principal role or a manual fine or jail adjustment.

Edits require a reason. Parole is in months, up to 99,999 total. RP points start at zero. Licence points start at the penal-code points. An officer may set either to 0–10,000 per row. Parole and both point types are record-only. Only the final fine and jail term use the existing collection and prison integrations.

| Permission | Access |
| --- | --- |
| `people.manage` and `people.negotiations` | Open the shared plea settings as police or DOJ |
| `people_settings.create` or `people_settings.edit` | First save or later saves, respectively, with both settings permissions |
| `sentences.create` and `people.view` | Process an accessible citizen, with report access for linked bookings |
| `sentences.negotiate` | Choose roles, a deal and negotiation notes |
| `sentences.adjust` | Edit individual amounts with a reason |
| `sentences.reduce` | Use the existing percentage reduction |

The three new permissions have no default rank grants. The usual department, administrator, record and duty checks still apply. Migration 007 adds nullable terms and outcome columns. Existing sentences keep their previous display.
