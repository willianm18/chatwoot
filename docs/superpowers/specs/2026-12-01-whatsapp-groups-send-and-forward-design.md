# WhatsApp groups: sending a new message and forwarding — design

**Date:** 2026-12-01
**Status:** Approved (brainstorming) — pending implementation plan
**Fork context:** native WhatsApp (Baileys/session) inboxes, `WHATSAPP_GROUPS_ENABLED=true`.

## Problem

Two group-related flows fail on the native WhatsApp inbox:

1. **"Enviar mensagem" on a group.** Searching a group by name lands on the group's
   contact page; clicking **"Enviar mensagem"** opens the *new conversation* composer,
   which shows **"Não há caixas de entrada disponíveis para iniciar uma conversa com
   este contato."** The composer lists inboxes through
   `Contacts::ContactableInboxesService`, whose `whatsapp_contactable_inbox` returns
   `nil` when the contact has no phone number. A group contact is addressed by its group
   JID (`…@g.us`, stored in `contact_inbox.source_id` / `contact.identifier`), not a
   phone number, so no inbox is offered.

2. **Forwarding involving groups.** Two independent failures:
   - **From a group → contact** fails with "não foi possível encaminhar". Our
     `Custom::Messages::ForwardService#validate_source_conversation!` deliberately blocks
     a group source.
   - **To a group** is impossible because the group never appears in the forward target
     list: `forwards#contacts` filters with `.where.not(phone_number: [nil, ''])` and
     `ForwardService#validate_target_contact!` requires a phone number.

## Goals

- Clicking "Enviar mensagem" on a group contact lands the agent in the group's existing
  conversation.
- Forwarding a message that lives inside a group works (re-sends content to the target).
- A group can be chosen as a forward target (appears in the search; the forward lands in
  the group's conversation).

## Non-goals

- Changing the global search bar behaviour (search still navigates to the contact page;
  we only change what the "Enviar mensagem" button does).
- Supporting the compose "new conversation" form for groups (we route to the existing
  conversation instead).
- Any change to how announcement-only groups reject sends — `AnnouncementGuard` already
  fails those with the correct message and that stays.

## Design

### Part 1 — "Enviar mensagem" on a group routes to the existing conversation (frontend only)

Approach **A** (chosen): a group has exactly one, already-synced conversation and does
not generate a ticket, so there is no reason to open the composer. When the compose
trigger is opened for a contact whose `group_type === 'group'`, instead of rendering the
new-conversation form, **navigate to the group's existing conversation**.

- **Where:** the compose trigger component used on the contact detail page (rendered with
  `:contact-id`). Detect the pre-selected contact being a group and, on trigger, resolve
  the group's conversation and `router.push` to it rather than opening the popover.
- **Resolving the conversation:** the group contact's conversation on its native inbox
  (the contact's group-type conversation). Route by its `display_id` (the id the
  dashboard uses — see AGENTS.md "Conversation ids").
- **Edge case:** if no group conversation exists (should not happen — groups sync with a
  conversation), fall back to the current behaviour (open the composer). We do **not**
  fabricate an empty group conversation.
- **Scope:** frontend only. No backend change, no new inbox listed, search bar untouched.

Alternative **B** (rejected): fix `ContactableInboxesService` so a group uses its
`contact_inbox` `source_id` and let the composer work. Rejected because the agent wants
to go straight to the conversation (not through the composer dialog), and B would edit
upstream code for no added value.

### Part 2 — Forwarding with groups (backend + forward UI, all fork-owned files)

#### 2(i) — Forward a message from inside a group → to a contact

Remove the source-group gate. `validate_source_conversation!` is over-cautious: the
forward re-sends `message.content` plus attachments to the **target** contact, and only
the target needs a phone (already enforced by `validate_target_contact!`). The source
message's author (possibly a LID participant) is irrelevant to addressing the target.

- Delete `validate_source_conversation!` and its call from `ForwardService#perform`.

#### 2(ii) — Forward a message → to a group

Let a group be a valid forward target.

- **Target search (`forwards#contacts`):** replace the "has phone number" filter with
  "has phone number **or** is a group with an `identifier`", so group contacts that have a
  thread on the source inbox appear. Mark each result as a group in the JSON
  (`forwardable_contact_json`) so the panel can render it without a phone number.
- **`validate_target_contact!`:** accept a group target (addressed by its
  `contact_inbox` / JID, not a phone number). Keep the phone requirement for individual
  targets.
- **`resolve_target_conversation!`:** for a group target, reuse the group's existing
  conversation on the source inbox instead of building a contact_inbox from the phone
  number. (The existing branch already reuses `target_contact.conversations.where(inbox:
  source_inbox)` — the key is not to fall into the phone-based
  `ContactInboxWithContactBuilder` path for a group that already has a thread.)
- **Sending:** no change. `Messages::MessageBuilder` → `MessageSender` already sends to a
  group via the group conversation's `contact_inbox.source_id` (the group JID) — this is
  the upstream groups feature.

Edge: an announcement-only group target will fail the send with
`AnnouncementGuard`'s existing message. Correct behaviour, not a bug.

## Files touched

**Part 1 (frontend, fork edit of upstream):**
- The compose trigger component on the contact detail page (branch on `group_type` to
  route to the group conversation). Register in CLAUDE.md "Mudanças nossas".

**Part 2 (all already fork-owned):**
- `app/services/custom/messages/forward_service.rb` — drop `validate_source_conversation!`;
  accept group target in `validate_target_contact!`; reuse group conversation in
  `resolve_target_conversation!`.
- `app/controllers/api/v1/accounts/conversations/forwards_controller.rb` — include groups
  in `contacts` search; mark group in `forwardable_contact_json`.
- Forward target panel / `forwardContactSearch.js` as needed to render a group entry
  (no phone).

## Testing

- **Backend (CI only — no local Ruby):**
  - `ForwardService`: forwarding from a group source to an individual target succeeds
    (regression for the removed gate).
  - `ForwardService`: forwarding to a group target lands in the group's existing
    conversation; individual target still requires a phone (unchanged).
  - `forwards#contacts`: a group with a thread on the source inbox appears in results; a
    group without a thread on the source inbox does not; individual phone filter still
    holds.
- **Frontend:**
  - Compose trigger for a group contact routes to the group conversation instead of
    opening the composer; a non-group contact still opens the composer.

## Rollback

- Part 1: revert the compose-trigger branch.
- Part 2: restore `validate_source_conversation!` and its call; restore the phone-only
  filter in `forwards#contacts` and `validate_target_contact!`.
