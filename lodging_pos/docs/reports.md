# The owner's reports

More → Reports on the owner's phone (v2 PR 10; the screens are the brief's "Owner reports (PR 10)"). This page holds what every figure **means**: the definitions the owner approved on 5 Dec 2026, and the test that holds each one. The brief owns the layout; this page owns the rules.

- **10a** (built): the month picker and the **Monthly summary**.
- **10b** (next): Cash & staff, Occupancy & beds.
- **10c** (then): the PDF.
- The desk's Reports link: after go-live. Until then the desk only builds the same rows for the parity test (`test/helpers/desk_report_rows.dart`).

## Where the figures come from

The phone reads the cloud's rows for one month and the span it is compared with (`OwnerReportsRepository.load`), named column by column like every other phone screen (`docs/sync.md`, "The owner's phone"). It never downloads a guest's details. The figures are pure Dart in `lib/features/reports/domain/`:

| File | What |
|---|---|
| `report_month.dart` | `ReportMonth` (a Nairobi calendar month), `ReportComparison`, `reportMonths` (the picker) |
| `report_rows.dart` | `ReportRows`: the money moves, the stays with their charges, the active beds, the grace minutes |
| `overstay.dart` | `overstaysOf`, `overstayWithin` |
| `monthly_summary.dart` | `monthlySummary` → `MonthlySummary` |

**One function for each figure.** A figure that Money, Today or Cash also shows is worked out by the function they use, never a copy: money by `moneyIn` (Money's `periodMoney` uses it), occupancy by `occupancyBetween` and `bedNightsAvailable` (Today's This month uses them), categories by `nightsLetByCategory` (Money's By category). `test/features/owner_app/parity_test.dart` ("Reports, the Monthly summary") checks that the phone's summary equals the desk's for each month, and that December's money, occupancy and categories equal Money's and Today's.

Tests: `test/features/reports/domain/monthly_summary_test.dart` (the rules), `test/features/owner_app/parity_test.dart` (phone = desk = Money and Today), `test/features/owner_app/presentation/owner_reports_screen_test.dart` (the screen).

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

An overstay that spans two months counts only the hours inside each month. The count is the number of stays with any overstay inside the month.

Test group: "1. overstay: past paid-until + grace, until covered, out, voided or now" (within grace: none; late checkout at 11:30: 30 minutes; extended within grace: none, at 14:00: three hours; a void ends it; still in the bed; across two months, 13 h and 11 h).

## 2. Bed-nights available

Beds, rooms and categories keep no opening or closing dates (only `created_at` and `is_active`), so a month's bed-nights available are **today's active beds in open rooms × the days** (to tonight while the month is current). A month in which beds were added or closed is counted with today's beds. If beds ever carry closing dates, this changes in one place.

Today's This month card and the report share **one** function: `occupancyBetween` (which calls `bedNightsAvailable`) in `dashboard/domain/dashboard.dart`.

Occupancy = bed-nights let ÷ bed-nights available, a whole percent. Bed-nights let are each stay's nights starting on the month's dates; nights a refund took back are not counted, voided stays are not counted.

Test group: "2. bed-nights available: today's active beds × the days" (including "the same function as Today's This month card").

## 3. Voids

- **In the summary**, a voided payment belongs to the **money's own date** (when it was received), shown as "KES N voided, not counted" and counted under Voids (number, KES). A November payment voided in December is November's.
- Voided payments and voided refund payouts are never in net, received or refunds paid.
- **Per person** (10b): by the **void's** date.

Test group: "3. voids: the summary counts them by the money's own date".

## 4. Check-ins, beds let, extensions

- **Check-ins** are check-in **events**: beds let together on one payment (a whole room) count **once**. Voided stays are left out. A check-in belongs to the month it happened in (Nairobi time).
- **Beds let** are counted apart: one per stay at those check-ins.
- **Extensions**: extension charges by when they were **recorded**; voided stays are left out.
- **Refunds**: refunds **paid** in the month (not voided), number and KES.
- **Shifts** (10b): a shift belongs to the month it was **opened**.

Test group: "4. check-ins are events; beds let are counted apart".

## 5. Comparisons

- The current month is compared with **last month up to the same moment** (5 Dec 09:30 against 5 Nov 09:30).
- A past month is compared with the **whole month before it**.
- Net: "▲ 8% vs November"; occupancy: "▼ 5 pts vs November" (points, not percent). With nothing the month before: "Nothing taken in November to compare" (no arrow).

Test group: "5. comparisons".

## Money

Net (the hero) = payments received − refunds paid, neither voided (`moneyIn`, as Money). Received and refunds paid are shown under it. Cash and M-Pesa are each method's net, as a share of the net (no split when the net is nothing).

By category: nights let at each stay's locked price, the value, and the average a night (value ÷ nights, rounded), as Money's By category.

Test groups: "money: the same rule as Money (moneyIn)", "by category: nights let, value, average a night".

## 6. The desk

No Reports link on the desk before go-live. `deskReportRows` (test only) builds the same rows from a desk's own database for the parity test.
