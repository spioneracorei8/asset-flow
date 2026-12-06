# 05 — UI/UX design system (simple, elderly-friendly, user-selectable theme)

> **สรุป (TH):** หน้าจอต้องเรียบง่ายกว่าเดิม — หนึ่งหน้ามีงานหลักงานเดียว ปุ่มใหญ่มีข้อความกำกับ ตัวอักษรเริ่มที่ 18px
> ปรับขนาดได้ 3 ระดับ สีธีมผู้ใช้เลือกเองได้ (มีชุดสำเร็จรูป + เลือกสีเอง) ระบบคำนวณสีตัวอักษรให้อ่านชัดอัตโนมัติ
> ทุกหน้าผ่าน WCAG 2.2 AA

## 1. Principles
1. **One main task per screen.** Lists show search + results; details open on their own page; long processes are step-by-step (wizard).
2. **Words before icons.** Every button has a Thai text label; icons are decoration only. No icon-only buttons except the close "×" (with `aria-label="ปิด"`).
3. **Big and calm.** Base text 18 px, line-height 1.6 (Thai vowels/tone marks need room), controls ≥ 48 px high, generous spacing; no text smaller than 16 px anywhere (tables included).
4. **Show status in words + colour + icon** (never colour alone): e.g. ● `รออนุมัติ`.
5. **Prevent mistakes.** Confirm destructive or financial actions with a summary dialog ("ยืนยันการยกเลิกใบแจ้งหนี้ 3 รายการ ยอดรวม 12,500.00 บาท"); disable the button while submitting; keep form data if the server rejects.
6. **Errors stay until fixed.** Field errors under the field in red text + icon; page-level error banner at top; toasts only for success (6 s, pausable). Server messages are the exact Thai strings from the specs.
7. **Same pattern everywhere** so users learn once (§5).

## 2. Typography
| Token | Normal | Large (`ใหญ่`) | Extra large (`ใหญ่มาก`) |
|---|---|---|---|
| `--font-size-base` | 18 px | 20 px | 22 px |
| body line-height | 1.6 | 1.6 | 1.6 |
| table cell | 17 px | 19 px | 21 px |
| small/meta (min) | 16 px | 18 px | 20 px |
| h1 / h2 / h3 | 30 / 24 / 20 | 34 / 27 / 22 | 38 / 30 / 24 |
| control height | 48 px | 52 px | 56 px |

- Font: **Sarabun** (Google Fonts, OFL) self-hosted via `next/font/local`, weights 400/500/600/700; numbers use `font-variant-numeric: tabular-nums` in tables and amounts. (Legacy font `SMART_DB_Heavent` is licensed and decorative; not used for body text.)
- Text uses `rem`; the size preference sets `html { font-size }` so browser zoom and OS settings still work up to 200 % without loss of content (WCAG 1.4.4, 1.4.10 reflow at 320 CSS px for forms; tables scroll inside their container).
- Thai line breaking: `word-break: normal; line-break: auto;` and `lang="th"` on `<html>`.

## 3. Colour and theming

### 3.1 Theme model
Each theme is defined by **one primary colour** chosen by the user; all other UI colours are derived with OKLCH so contrast stays correct:

| Token | Derivation (OKLCH) | Use |
|---|---|---|
| `--primary` | user colour, lightness clamped so that `--on-primary` reaches ≥ 4.5:1 | main buttons, active menu, links |
| `--on-primary` | white or near-black, whichever gives the higher contrast | text on primary |
| `--primary-soft` | L 0.95, C × 0.25 | selected rows, chips background |
| `--primary-strong` | L − 0.12 | hover/pressed |
| `--focus-ring` | primary at L 0.55, 3 px outline + 2 px offset | keyboard focus (always visible) |
| Neutrals | fixed slate scale (`--bg`, `--surface`, `--border`, `--text` #1F2937, `--text-muted` #4B5563 — muted still ≥ 7:1 on white) | |
| Semantic (fixed, not themeable) | success #1B7F3B, warning #8A5A00 on #FFF4D6, error #B42318, info #175CD3 | statuses, alerts |

Rules: semantic colours never change with the theme (so "red = error" stays true). Every derived pair is checked at runtime by `contrast(a,b) ≥ 4.5` (text) / `≥ 3` (UI components); if a custom colour cannot reach it the picker shows `สีนี้อ่านยาก ระบบปรับให้เข้มขึ้นอัตโนมัติ` and uses the adjusted value.

### 3.2 Presets (user picks in Profile → การแสดงผล)
| Preset | Primary | Note |
|---|---|---|
| `สีเดิมของ NitiFlow` | #FFD517 brand yellow with dark text (`--on-primary` #1F2937); accent #FF7617 | matches legacy brand |
| `น้ำเงินสบายตา` (default) | #1D4ED8 | best overall contrast |
| `เขียวมรกต` | #047857 | |
| `ม่วง` | #6D28D9 | |
| `ส้มอิฐ` | #C2410C | |
| `เทาเข้ม` | #334155 | |
| `กำหนดเอง` | any hex via colour picker + hex input | auto-adjusted for contrast |

Modes: `สว่าง` (default), `มืด`, `ความคมชัดสูง` (black/white/yellow focus, borders 2 px). Mode and preset are independent. Preferences are saved per user in `identity` and applied server-side in the root layout (no flash of wrong theme) via CSS variables on `<html data-theme data-mode data-font-size>`.

Organisation default: AdminAF may set the default preset for new users (Settings → การแสดงผลเริ่มต้น).

## 4. Layout
- Top bar (64 px): logo, current project selector (searchable, shows code + name), role switcher (`บทบาท: เจ้าหน้าที่บัญชี ▾`), notification bell with count, user menu (Profile, การแสดงผล, ออกจากระบบ).
- Sidebar (280 px, collapsible to 88 px with labels under icons — never hidden labels on hover only): groups from `spec/04 §3.2`, only menus the active role can view. Current page highlighted with background + left bar.
- Content max width 1440 px; page header has breadcrumb (`หน้าแรก / รายรับ / ใบแจ้งหนี้`), page title, one **primary action** on the right (e.g. `+ สร้างใบแจ้งหนี้`), secondary actions in a `เพิ่มเติม ▾` menu.
- Sticky bottom action bar on forms: `บันทึก` (primary), `บันทึกร่าง` (if allowed), `ยกเลิก` (text button) — always in the same order and place.
- Responsive: desktop first (1280–1920) like legacy; tablet (≥ 768) supported for on-site staff (lists become cards, forms single column); phones only for the phase-2 resident portal and approvals inbox.

## 5. Page patterns (all modules use these; prompts reference them by name)
| Pattern | Contents |
|---|---|
| **P-LIST** | Search box (placeholder says what can be searched), `ตัวกรอง` button opening a side panel with at most the filters in the module spec, active filter chips with ×, status tabs with counts when the spec has tabs, table, pagination (`แสดง 1–20 จาก 1,234 รายการ`, page size 20/50/100), bulk action bar appears only when rows are selected (`เลือกแล้ว 3 รายการ — อนุมัติ \| ยกเลิก`), export button if permitted. Saved filters per user. Empty state with a short sentence and the primary action. |
| **P-DETAIL** | Header card (document number large, status chip, key amounts), then tabs or sections (ข้อมูลทั่วไป, รายการ, การลงบัญชี, ไฟล์แนบ, ประวัติ). Actions allowed for the current status and role only (server returns `allowed_actions`). |
| **P-FORM** | Single column on ≤ 1280 px, two columns max on wide screens; sections with titles; required fields marked `*` and the text `จำเป็น`; helper text under complex fields; live totals panel for documents with lines; unsaved-changes guard. |
| **P-WIZARD** | Steps with numbers and names (`1 เลือกโครงการ → 2 เลือกรายการ → 3 ตรวจสอบ → 4 ยืนยัน`), back/next, review step shows everything before submit. Used for: create invoices in batch, receipts against many invoices, PV from PAs, imports, period close, financial report package. |
| **P-IMPORT** | Download template → upload file → validation result (rows OK / errors with row, column, Thai reason, downloadable error file) → confirm import (all-or-nothing as spec says) → result. |
| **P-APPROVAL** | Inbox of items waiting for the user, filters by type, approve/reject with mandatory reason on reject, step-up re-auth (spec/03 §3). |
| **P-PREVIEW-GL** | Table of Dr/Cr legs before posting (account code + name, Dr, Cr, totals, balanced indicator). Used wherever legacy had "preview GL". |
| **P-PRINT** | Generates PDF server-side; shows progress for async jobs; then `ดาวน์โหลด` / `เปิดดู`. |

## 6. Components (shadcn/ui on Radix primitives, restyled with tokens)
Button (primary/secondary/text/danger; loading state with spinner + text `กำลังบันทึก…`), Input, NumberInput (Thai-locale formatting, `,` thousands, 2 decimals, right-aligned, accepts paste with commas), MoneyInput, DateInput (**Buddhist-era** calendar, full Thai month names, typing `dd/mm/yyyy` in พ.ศ., min/max from server "selectable range" APIs e.g. open periods), DateRange, Select/Combobox (searchable, async for projects/customers/vendors/accounts with `code — name` labels), Checkbox, Radio, Switch with text, Textarea with counter, FileDrop (shows allowed types/size in Thai), Table (sticky header, 56 px rows, zebra, right-aligned numbers, sortable headers with arrow + text for screen readers, column chooser, horizontal scroll inside container), StatusChip, Alert/Banner, Dialog/ConfirmDialog (summary + checkbox `ฉันตรวจสอบแล้ว` for high-impact actions), Drawer (filters), Tabs, Stepper, Toast, Skeleton, EmptyState, Pagination, Breadcrumb, Avatar, NotificationCenter, PdfViewer (sandboxed).

Status chip colours (text always shown):
| Meaning | Style |
|---|---|
| Draft / ร่าง | neutral grey bg, dark text |
| Waiting / รออนุมัติ, รอดำเนินการ | warning bg #FFF4D6, text #8A5A00, clock icon |
| Done / อนุมัติ, ชำระแล้ว, ใช้งาน | success bg #E7F6EC, text #1B7F3B, check icon |
| Partial / ชำระบางส่วน | info bg #E8F1FD, text #175CD3, half-circle icon |
| Rejected / Cancelled / ยกเลิก, ไม่อนุมัติ | error bg #FDECEA, text #B42318, x icon |
| Overdue / เกินกำหนด | error outline, bold text |
Legacy status colours (e.g. COA `#FDE000`, `#B8DE6F`, `#FF875B`, `#E5E5E5`) are mapped to these accessible styles; the legacy hex is not required.

## 7. Content and language
- Thai first; English only for codes/terms users already use (PO, PA, PV, GL, VAT, WHT).
- Use plain verbs on buttons: `บันทึก`, `ส่งอนุมัติ`, `อนุมัติ`, `ไม่อนุมัติ`, `ยกเลิกเอกสาร`, `พิมพ์`, `ดาวน์โหลด`, `นำเข้า`, `ส่งออก Excel`.
- Numbers: `1,234.50` + `บาท` in summaries; dates `02/12/2569`; times 24 h.
- Never show raw codes like `PERIOD_LOCKED` to users; show the Thai message (spec strings) and keep the code in a "รายละเอียดสำหรับผู้ดูแลระบบ" expandable area.

## 8. Accessibility checklist (CI + manual)
- axe-core in Playwright for every page: 0 serious/critical violations.
- Keyboard: all actions reachable; logical tab order; `Esc` closes dialogs; focus returns to the trigger.
- Screen reader names for controls; tables have `<caption>` (visually hidden ok) and header scopes.
- Target size ≥ 44×44 px (WCAG 2.5.8 AA requires 24; we exceed it).
- Motion: respects `prefers-reduced-motion` + user switch; no auto-moving content.
- Session timeout warning 2 minutes before idle expiry with `ต่อเวลา` button (WCAG 2.2.1).
- Usability test with ≥ 5 users aged 55+ before go-live: each completes "สร้างใบแจ้งหนี้", "รับชำระเงิน", "อนุมัติ PO" without help; record time and errors in `checklists/usability-report.md`.

## 9. Simplifications vs legacy (apply in every module)
| Legacy | v2 |
|---|---|
| Many buttons visible on list pages | one primary action + `เพิ่มเติม ▾`; row actions in a `⋯ จัดการ` menu with text labels |
| Small 14–16 px text, light grey labels | 18 px base, dark labels |
| Filters always expanded | search + filter drawer with chips |
| Modal-in-modal flows | wizard pages |
| Colour-only status | chip with text + icon |
| Toast for errors | persistent field/page errors |
| Date pickers in Gregorian in some screens | Buddhist era everywhere |
| Inconsistent placement of Save/Cancel | sticky action bar, same order |
