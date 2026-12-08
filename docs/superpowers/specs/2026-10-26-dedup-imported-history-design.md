# Dedup of imported WhatsApp history — design

Date: 2026-10-26
Status: approved, ready for implementation plan
Backlog: item 2 in `.claude/CLAUDE.md` ("Saneamento do histórico importado")

## Context

The native WhatsApp connector receives a history dump from the phone **on every pairing**
(`Whatsapp::Session::Inbound::Handlers::HistorySync`). Whether the pile is kept is decided by
`requested?` — the inbox `history_sync` toggle, the "import old conversations" button, or an
on-demand request. When nothing asked, the importer keeps only the *gap* (messages newer than
`Inbound::Coverage.watermark`, i.e. what arrived while the session was down) and drops the
*archive* (everything older). When something asked, the whole archive is filed too, each message
written with `imported: true` and its original timestamp (`Import::HistorySettlement`,
`Import::SilentWrite`).

When a number that already had conversations from **another connector** (e.g. an API/WAHA inbox
whose conversations were moved into the native inbox) is paired with `history_sync` on, the archive
re-files that same history as a second copy. The result, measured on a real base: a handful of
"dump" conversations, each mixing the contact's genuine recent conversation with a large block of
imported history. A big share of the imported rows duplicate originals that already exist (with
their real attachments) in the per-event conversations; the rest are genuinely unique history from
**before** the other connector ever covered the channel, and exist nowhere else.

Imported media arrives as a record only (`content_attributes.history_media: true`, no attachment),
so duplicated media shows up broken in the dump conversation while the original (with the file)
sits in its proper conversation.

## Goal

Remove the **duplicated** imported messages from an account, keeping the originals untouched, and
**preserve** the unique (orphan) imported history in place.

## Non-goals

- Recovering files for media that has none. Orphan `history_media` rows stay broken — the file was
  never downloaded and cannot be reconstructed. The dedup creates no attachments.
- Touching the original (non-imported) messages or their conversations.
- Transferring `source_id` from the imported row to its original twin. (See "source_id", below.)
- Archiving orphans into a separate conversation. They stay where they are.
- Changing the `history_sync` toggle. Keeping it **off** is the operational rule that stops the
  mess from recurring; it is out of scope for this tool.

## Classification rule (per imported message)

Scope: messages of the account with `message_type` in {incoming, outgoing} and
`Import::IMPORTED_SQL` true. For each, look for an **original twin** — a message of the **same
contact** (any of that contact's conversations in the account), **not** `Import::IMPORTED_SQL`,
**same `message_type`**, `created_at` within **±60 s** — and then:

- **text** (imported row is not `history_media`, normalized text non-empty): twin's normalized text
  equals the imported row's normalized text. Normalization strips the WhatsApp signature prefix
  `*Name*:\n` (regex `\A\*[^\n]*\*:[ \t]*\r?\n`) and trims surrounding whitespace.
- **media** (imported row is `history_media: true`): any twin in the window that **has an
  attachment**. Matched on direction + time only — there is no content to compare, and the imported
  media has no file to hash.

If a twin is found → **duplicate**. Otherwise → **orphan**.

The rule is deliberately conservative: a false negative (real duplicate judged orphan) only leaves
residue; a false positive (orphan judged duplicate) deletes unique history. The ±60 s text branch
is safe because the text equality is the real discriminator. The media branch is the weakest point,
but a media orphan is pre-coverage history for which no original exists in any window, so it cannot
be matched by accident; and since `source_id` is not transferred, a mispaired media twin is
harmless (only the imported duplicate is deleted; the original stays intact).

## Actions

- **duplicate** → delete the imported message. The original (with its real attachment) remains in
  its own conversation. Deletion must not fire webhooks/automations/cable "message deleted" noise —
  consistent with the silent nature of imported history (the implementation plan decides
  `delete_all` by id vs `destroy`, and whether any conversation counters need refreshing).
- **orphan** → keep in place (both text and media). Orphan media stays as a broken record; its
  surrounding context still reads.

No conversation should be emptied: orphans keep every dump conversation non-empty. The plan
verifies this and refreshes `last_activity_at`/last-message pointers only if a deleted row was the
conversation's newest (dump duplicates are archive, older than the real messages, so normally not).

## source_id

Not transferred. Rationale: the imported history is old, already-resolved traffic (reactions/quoted
replies on it have no practical value), and the media branch is exactly where a wrong pairing could
put a `source_id` on the wrong original. The only cost of skipping it is that, **if `history_sync`
were turned back on**, a future pairing's `unstored` check (which dedups by `source_id`) would no
longer recognize the deleted rows and could re-import them. That risk is governed entirely by the
toggle: with `history_sync` off, the archive is never filed again, so the deletion is permanent and
nothing re-imports. Keeping the toggle off is the guard; `source_id` transfer is not needed.

(If a future install must keep `history_sync` on, revisit this: transfer `source_id` for the
**text** duplicates only — confident matches — and still skip media.)

## Dry-run vs apply

- **Dry-run is the default.** It reads only and reports, per account and per conversation: imported
  total, duplicates (to delete) and orphans (to keep), broken down by text/media and direction, plus
  the list of message ids that would be deleted.
- **Apply** is explicit (a flag). It performs the deletions inside a transaction. A database dump
  (`pg_dump` + attachments) is taken before apply — operational precondition, outside the tool.
- **Idempotent:** a second run finds zero duplicates (the originals remain; the imported duplicates
  are gone; orphans still match nothing).

## Code structure (fork)

- Service `Custom::ImportedHistoryDedup` — takes `account:`, `window_seconds: 60`, `apply: false`;
  `perform` returns a structured report. All queries in ActiveRecord (no raw SQL), reusing
  `Import::IMPORTED_SQL`.
- Rake wrapper under `lib/tasks/custom/` (first task there), dry-run by default, apply behind an
  explicit argument/flag. Prints the report.
- Spec under `spec/` mirroring the service location.

Marked as fork code (`custom` namespace) per `.claude/CLAUDE.md`.

## Running against a live base

The dry-run is read-only and can run on a live container without a rebuild: `docker cp` the service
+ rake files into the running image under the app path and invoke the rake task. Apply runs the same
way, only after the `pg_dump` and explicit go-ahead.

## Specs to cover

- Text duplicate (with `*Name*:\n` signature prefix on the imported side) is detected and deleted;
  original untouched.
- Media duplicate (imported `history_media`, original has attachment) is detected and deleted;
  original attachment untouched.
- Orphan (no twin in the window) is preserved.
- Near-miss text (twin exists but text differs) → orphan, preserved.
- Twin outside the ±60 s window → orphan.
- Opposite direction → not matched.
- Dry-run deletes nothing.
- Idempotence: second apply is a no-op.
