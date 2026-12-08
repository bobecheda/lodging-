# The owner's reports

More → Reports on the owner's phone (v2 PR 10; the screens are the brief's "Owner reports (PR 10)"). This page holds what every figure **means**: the definitions the owner approved on 5 Dec 2026, and the test that holds each one. The brief owns the layout; this page owns the rules.

- **10a** (built): the month picker and the **Monthly summary**.
- **10b** (built): **Cash & staff** and **Occupancy & beds**, under the summary on the same page (three section titles, one scroll).
- **10c** (built): **Download PDF**: the month shown, as an A4 PDF through the share sheet.
- The desk's Reports link: after go-live. Until then the desk only builds the same rows for the parity test (`test/helpers/desk_report_rows.dart`).

## Where the figures come from

The phone reads the cloud's rows for one month and the span it is compared with (`OwnerReportsRepository.load`), and for Cash & staff the Cash page's own rows (`OwnerReportsRepository.staff`, through `OwnerCashRepository`) plus the month's voids and refund requests, named column by column like every other phone screen (`docs/sync.md`, "The owner's phone"). It never downloads a guest's details. The figures are pure Dart in `lib/features/reports/domain/`:

| File | What |
|---|---|
| `report_month.dart` | `ReportMonth` (a Nairobi calendar month), `ReportComparison`, `reportMonths` (the picker) |
| `report_rows.dart` | `ReportRows`: the money moves, the stays with their charges, the active beds (`ReportBed`: room, label, category), the grace minutes |
| `overstay.dart` | `overstaysOf`, `overstayWithin`, `overstayInMonth` |
| `monthly_summary.dart` | `monthlySummary` → `MonthlySummary` |
| `cash_staff.dart` | `StaffRows`, `cashAndStaff` → `CashStaffReport` (10b) |
| `occupancy_beds.dart` | `occupancyAndBeds` → `OccupancyBedsReport` (10b) |

**One function for each figure.** A figure that Money, Today or Cash also shows is worked out by the function they use, never a copy: money by `moneyIn` (Money's `periodMoney` uses it), occupancy by `occupancyBetween` and `bedNightsAvailable` (Today's This month uses them), categories by `nightsLetByCategory` (Money's By category). `test/features/owner_app/parity_test.dart` ("Reports, the Monthly summary") checks that the phone's summary equals the desk's for each month, and that December's money, occupancy and categories equal Money's and Today's. Cash & staff is built from Cash's own drawer chain and decisions (`drawerChain`, `cashPageOf`), so a shift's expected, counted and decision are Cash's by construction; "Reports, Cash & staff and Occupancy & beds" checks phone = desk and each shift against Cash's.

Tests: `test/features/reports/domain/monthly_summary_test.dart`, `cash_staff_test.dart` and `occupancy_beds_test.dart` (the rules), `test/features/owner_app/parity_test.dart` (phone = desk = Money and Today), `test/features/owner_app/presentation/owner_reports_screen_test.dart` (the screen).

## Months

- A month is a **Nairobi** calendar month: 00:00 on the 1st to 00:00 on the 1st of the next, East Africa Time. A moment late on 31 Oct UTC can already be November.
- The current month runs **to date**: its money stops at now and its nights at tonight. The picker says "December 2026 (to date)".
- The picker lists this month back to the month of the **first payment**, newest first.
- **A night belongs to the date it starts.** The night of 30 Nov (out 1 Dec at 10:00) is November's.

Test group: "months are Nairobi months; the current one is "to date"", "a night belongs to the date it starts".

## 1. Overstay

A stay is **overstaying** from its paid-until + grace minutes (`grace_minutes`, BR-6) until the first of:

- a charge that covers it (an extension or a late-checkout charge, when it was recorded);
- checkout;
- a **void** of the stay;
- now, while it is still in the bed.

An overstay that spans two months counts only the hours inside each month (`overstayInMonth`, used by the summary and by Occupancy & beds). The count is the number of stays with any overstay inside the month.

Test group: "1. overstay: past paid-until + grace, until covered, out, voided or now" (within grace: none; late checkout at 11:30: 30 minutes; extended within grace: none, at 14:00: three hours; a void ends it; still in the bed; across two months, 13 h and 11 h).

## 2. Bed-nights available

Beds, rooms and categories keep no opening or closing dates (only `created_at` and `is_active`), so a month's bed-nights available are **today's active beds in open rooms × the days** (to tonight while the month is current). A month in which beds were added or closed is counted with today's beds. If beds ever carry closing dates, this changes in one place.

Today's This month card and the report share **one** function: `occupancyBetween` (which calls `bedNightsAvailable`) in `dashboard/domain/dashboard.dart`.

Occupancy = bed-nights let ÷ bed-nights available, a whole percent. Bed-nights let are each stay's nights starting on the month's dates; nights a refund took back are not counted, voided stays are not counted.

Test group: "2. bed-nights available: today's active beds × the days" (including "the same function as Today's This month card").

## 3. Voids

- **In the summary**, a voided payment belongs to the **money's own date** (when it was received), shown as "KES N voided, not counted" and counted under Voids (number, KES). A November payment voided in December is November's.
- Voided payments and voided refund payouts are never in net, received or refunds paid.
- **Per person** (10b, Cash & staff): by the **void's** date. A December void of a November payment is November's money and the person's December void.

Test group: "3. voids: the summary counts them by the money's own date".

## 4. Check-ins, beds let, extensions

- **Check-ins** are check-in **events**: beds let together on one payment (a whole room) count **once**. Voided stays are left out. A check-in belongs to the month it happened in (Nairobi time).
- **Beds let** are counted apart: one per stay at those check-ins.
- **Extensions**: extension charges by when they were **recorded**; voided stays are left out.
- **Refunds**: refunds **paid** in the month (not voided), number and KES.
- **Shifts** (10b): a shift belongs to the month it was **opened**.

Test group: "4. check-ins are events; beds let are counted apart".

## Cash & staff (10b)

**People.** Everyone who **opened a shift** in the month is listed, one line each (grouped by user id). Someone with no shift of their own in the month who **made a void or asked for a refund** in it (a supervisor, the owner) is listed too (8 Dec 2026): their line says what they did ("No shifts · 1 void", "No shifts · 2 refunds requested"; red text when they made a void), and opened it shows only Voids made, Refunds requested and one "No shifts" line (no shift figures), sorted by the same rule (no problems, so after those with some, by name). Names come from `users` (`loadUsers`; "Unknown user" if missing). In the PDF the same. A shift belongs to the month it was **opened** (opened 30 Nov 22:00, closed 1 Dec: November's); the current month stops at now.

Each person opens to:

- **Shifts**, oldest first: when it was opened, expected and counted (Cash's figures), and how it ended: *Exact*, *Exact · on recount*, *Short KES 300 · approved*, *… · rejected*, *… · waiting for review*, or *Still open*.
- **Matched first time**: closes that matched on the first count. **Matched on recount**: matched only on the second count.
- **Needed review**: closes that didn't match on the recount, split approved / rejected / waiting (no decision yet), by Cash's decisions.
- **Total short** and **total over**: counted − expected over their closed shifts, the short ones and the over ones added apart (both shown as positive amounts).
- **Voids made**: voids they made, by the **void's** date.
- **Refunds requested**: refund requests they made, by when they were **requested**, number and KES.

**Order:** most problems first (closes that needed review + matched on recount), then the most short + over, then by name. The line under the name is "6 shifts · 3 needed review · short KES 400 · over KES 200" (parts left out when nothing), in red when there are problems.

**The drawer** in the month:

- **Checks**: drawer checks counted in the month, and how many **matched** (didn't need review).
- **Collections**: each one's time, KES **taken** and KES **left** (counted − taken).
- **Starting cash**: when it was counted and how much, if that happened in the month.

Test file: `cash_staff_test.dart` ("a shift belongs to the month it was opened", "per person: closes, reviews, short and over", "voids by the void's date; refunds by when they were requested", "most problems first …", "the drawer: checks, collections, the starting cash").

## Occupancy & beds (10b)

- **By day**: one bar a day to today (a past month: every day), each day's occupancy by `occupancyBetween` for that one day, as Today. Today's bar is solid marine. The chart says its figures in words for a screen reader (first and last day, highest, lowest, today).
- **Busiest and quietest weekday**: the weekday with the most and the fewest bed-nights let **on average** over its days in the month. Ties go to the earlier weekday (Monday first). None when no night was let.
- **By category**: each category's nights let (Money's `nightsLetByCategory`) over **that category's** active beds × the days. A category with no active beds now (only closed ones) shows its nights and "—". Most nights first, then by name.
- **Stays**: stays **checked in** during the month (voided stays left out), and their average length in nights (refunded nights left out), "2.5 nights".
- **Overstays**: the summary's count, their total time inside the month, and the longest ("3 h", its bed under it).
- **Beds**: each active bed's nights let in the month (refunded nights out, voided stays out). **Most let**: the top five; **least let**: the bottom five, idle beds first. With ten beds or fewer, the beds are split in two halves so none is shown twice.

Test file: `occupancy_beds_test.dart` ("occupancy by day: Today's rule, one day at a time", "busiest and quietest weekday …", "by category: Money's nights, over that category's beds", "stays checked in during the month …", "overstays: the summary's count …", "beds: the nights each was let, most and least").

## 5. Comparisons

- The current month is compared with **last month up to the same moment** (5 Dec 09:30 against 5 Nov 09:30).
- A past month is compared with the **whole month before it**.
- Net: "▲ 8% vs November"; occupancy: "▼ 5 pts vs November" (points, not percent). With nothing the month before: "Nothing taken in November to compare" (no arrow).

Test group: "5. comparisons".

## Money

Net (the hero) = payments received − refunds paid, neither voided (`moneyIn`, as Money). Received and refunds paid are shown under it. Cash and M-Pesa are each method's net, as a share of the net (no split when the net is nothing).

By category: nights let at each stay's locked price, the value, and the average a night (value ÷ nights, rounded), as Money's By category.

Test groups: "money: the same rule as Money (moneyIn)", "by category: nights let, value, average a night".

## The PDF (10c)

**Download PDF** (under the month picker) makes the month on screen into an A4 PDF and offers it through the phone's share sheet (on the web build, a download). It says what the screen says, nothing more:

- **The same figures and words.** `reportDocument` (`reports/domain/report_document.dart`) lays the three reports out as sections of lines from the same `MonthlySummary`, `CashStaffReport` and `OccupancyBedsReport` the screen shows, with the screen's own words (`summaryLine`, `resultLine`, `occupancyWords`, `weekdaysLine`, `hoursLine`…; the chart sentence and the weekday line are shared with the screen). Everything a person row hides on the screen is shown opened.
- **Paper has no coloured arrows:** a change line is written as a screen reader hears it, "Up 8% vs November", "Down 5 pts vs November" (`changeWords`).
- **The head:** the receipt's wordmark (the lodging name in Pirata One, LODGING under it), "Monthly report", the month as the picker says it ("December 2026 (to date)"), and "Generated Thu 31 Dec 2026, 21:05" (the server's time, Nairobi; `generatedLine`). The foot repeats it with "Page n of m".
- **Offline** (the figures already loaded): it can still be made, and it says "No internet: the figures as loaded Sat 5 Dec, 09:30." under the head.
- **The file:** "UB40 report December 2026.pdf" (`reportFileName`: the lodging name without characters a file name can't hold, the month without "(to date)").
- **Fonts:** the receipt's (`ReceiptFonts`, from the app's assets), embedded; every character a report uses is checked to be in them. Black and greys only; a long month runs over several pages (a card breaks between its lines; a card's title, and a section's, always stays with its first line).
- **Where it lives:** the sizes and greys in `app/theme/report_print_style.dart` (`ReportPrintStyle`, beside the receipt's); the page in `reports/presentation/report_pdf.dart`; the share sheet in `owner_app/presentation/owner_report_pdf.dart`, the only phone-app file allowed to import `printing` (`test/policy/owner_app_test.dart`; receipts are still never printed from the phone).
- **When it fails** (the share sheet refused, a font missing): "The PDF couldn't be made. Try again." under the button.

Tests: `test/features/reports/domain/report_document_test.dart` (what it says), `test/features/reports/presentation/report_pdf_test.dart` (A4, the file name, pages, the fonts), `owner_reports_screen_test.dart` ("Download PDF (10c)").

## 6. The desk

No Reports link on the desk before go-live. `deskReportRows` (test only) builds the same rows from a desk's own database for the parity test.
