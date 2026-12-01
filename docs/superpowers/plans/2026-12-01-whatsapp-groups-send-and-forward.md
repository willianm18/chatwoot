# WhatsApp groups: send and forward — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let agents send to a WhatsApp group from its contact page, forward messages that live inside a group, and forward any message to a group.

**Architecture:** Three fronts. (1) Frontend-only: the "Enviar mensagem" button on a group contact routes straight to the group's existing conversation instead of opening the composer. (2) Backend: `ForwardService` drops the source-group gate and accepts a group as target. (3) Backend + forward panel: the forward target search includes groups and the panel allows selecting one.

**Tech Stack:** Rails (RSpec), Vue 3 `<script setup>` (vitest), native WhatsApp (Baileys/session) inboxes.

## Global Constraints

- Design spec: `docs/superpowers/specs/2026-12-01-whatsapp-groups-send-and-forward-design.md`.
- **No local Ruby/Postgres** — backend specs are validated on CI only. After a backend task, dispatch CI: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="<space-separated spec files>"`. Do not claim backend specs pass locally.
- Frontend specs run with `pnpm test <file>` (never `pnpm test -- <file>`).
- i18n: new keys go in the fork overlay `app/javascript/dashboard/i18n/fazer-ai/locale/<locale>/conversation.json` in **en, pt_BR and es** (all three, or the coverage check fails). Never edit upstream locale trees.
- Any edit to an upstream file must be registered in `.claude/CLAUDE.md` under "Mudanças nossas" (Task 6).
- Conversation ids in the dashboard are `display_id` (the contact-conversations partial sends `json.id conversation.display_id`).
- Pre-commit hook needs `bundle` (absent here); commit with `--no-verify` and let CI lint.
- Tailwind utilities only; no scoped CSS.

---

### Task 1: Forward from inside a group → remove the source-group gate

**Files:**
- Modify: `app/services/custom/messages/forward_service.rb`
- Test: `spec/services/custom/messages/forward_service_spec.rb`

**Interfaces:**
- Produces: `Custom::Messages::ForwardService#perform` no longer raises for a group source conversation.

- [ ] **Step 1: Replace the existing "refuses forwarding from a group" test with a success test**

In `spec/services/custom/messages/forward_service_spec.rb`, find and delete this example (around line 108):

```ruby
    it 'refuses forwarding from a group conversation' do
      group_conversation = create(:conversation, account: account, inbox: inbox, group_type: :group)
      message = create(:message, account: account, inbox: inbox, conversation: group_conversation,
                                 message_type: :incoming, content: 'oi')
      expect do
        described_class.new(conversation: group_conversation, message_ids: [message.id],
                            target_contact: target_contact, user: agent).perform
      end.to raise_error(ArgumentError, /group/)
    end
```

Replace it with:

```ruby
    it 'forwards a message that lives inside a group to an individual target' do
      group_conversation = create(:conversation, account: account, inbox: inbox, group_type: :group)
      message = create(:message, account: account, inbox: inbox, conversation: group_conversation,
                                 message_type: :incoming, content: 'repasse do grupo')

      target = described_class.new(conversation: group_conversation, message_ids: [message.id],
                                   target_contact: target_contact, user: agent).perform

      expect(target.contact).to eq(target_contact)
      expect(target.messages.outgoing.last.content).to eq('repasse do grupo')
    end
```

- [ ] **Step 2: Verify the test fails (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/services/custom/messages/forward_service_spec.rb"`
Expected: the new example FAILS with `ArgumentError: Forwarding from a group conversation is not supported` (gate still present). Confirm via `gh run watch` / `gh run view --log-failed`.

- [ ] **Step 3: Remove the gate**

In `app/services/custom/messages/forward_service.rb`, delete the `validate_source_conversation!` call from `#perform`:

```ruby
  def perform
    validate_source_inbox!
    validate_target_contact!
    messages = load_forwardable_messages!
    target_conversation = resolve_target_conversation!
    messages.each { |message| forward(message, target_conversation) }
    target_conversation
  end
```

And delete the method itself and its comment:

```ruby
  # Phase 1 forwards 1:1 conversations only. A group source message can come from a LID
  # participant with no phone, which the target resolution cannot address; gate it out.
  def validate_source_conversation!
    raise ArgumentError, 'Forwarding from a group conversation is not supported' if conversation.group_type_group?
  end
```

- [ ] **Step 4: Verify the test passes (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/services/custom/messages/forward_service_spec.rb"`
Expected: all examples in the file PASS.

- [ ] **Step 5: Commit**

```bash
git add app/services/custom/messages/forward_service.rb spec/services/custom/messages/forward_service_spec.rb
git commit --no-verify -m "fix(forward): allow forwarding a message that lives inside a group"
```

---

### Task 2: Forward to a group → accept a group target in ForwardService

**Files:**
- Modify: `app/services/custom/messages/forward_service.rb`
- Test: `spec/services/custom/messages/forward_service_spec.rb`

**Interfaces:**
- Consumes: Task 1's gate-free `#perform`.
- Produces: a group `target_contact` (no phone) is accepted; the forward lands in the group's existing conversation on the source inbox. An individual target with no phone still raises `ArgumentError`.

- [ ] **Step 1: Write the failing tests**

Add to `spec/services/custom/messages/forward_service_spec.rb`, inside `describe '#perform'`:

```ruby
    context 'when the target is a group' do
      let(:group_contact) do
        create(:contact, account: account, phone_number: nil, group_type: :group,
                         identifier: '120363000000000000@g.us')
      end
      let(:group_contact_inbox) do
        create(:contact_inbox, contact: group_contact, inbox: inbox, source_id: '120363000000000000@g.us')
      end
      let!(:group_conversation) do
        create(:conversation, account: account, inbox: inbox, contact: group_contact,
                             contact_inbox: group_contact_inbox, group_type: :group)
      end

      def forward_to_group(message_ids)
        described_class.new(conversation: source_conversation, message_ids: message_ids,
                            target_contact: group_contact, user: agent).perform
      end

      it 'forwards into the group existing conversation' do
        message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                   message_type: :incoming, content: 'manda pro grupo')

        expect { forward_to_group([message.id]) }.not_to change(Conversation, :count)
        expect(group_conversation.reload.messages.outgoing.last.content).to eq('manda pro grupo')
      end
    end

    it 'raises for an individual target without a phone number' do
      no_phone = create(:contact, account: account, phone_number: nil)
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: 'oi')

      expect do
        described_class.new(conversation: source_conversation, message_ids: [message.id],
                            target_contact: no_phone, user: agent).perform
      end.to raise_error(ArgumentError, /phone number/)
    end
```

- [ ] **Step 2: Verify they fail (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/services/custom/messages/forward_service_spec.rb"`
Expected: the group example FAILS (target validation raises "This contact has no phone number"); the individual-no-phone example PASSES already.

- [ ] **Step 3: Accept group targets**

In `app/services/custom/messages/forward_service.rb`, change `validate_target_contact!`:

```ruby
  # A native WhatsApp contact is addressed by its contact_inbox source_id. An individual
  # needs a phone number to derive one; a group is addressed by its JID and already has a
  # thread, so it is accepted without a phone.
  def validate_target_contact!
    return if target_contact.group_type_group?
    raise ArgumentError, 'This contact has no phone number' if target_contact.phone_number.blank?
  end
```

And change `resolve_target_conversation!` so a group reuses its existing conversation and never falls into the phone-based builder:

```ruby
  def resolve_target_conversation!
    existing = target_contact.conversations.where(inbox: source_inbox).order(:created_at).last
    return existing if existing

    raise ArgumentError, 'This group has no conversation on this inbox to forward into' if target_contact.group_type_group?

    contact_inbox = ::ContactInboxWithContactBuilder.new(
      inbox: source_inbox,
      contact_attributes: {
        name: target_contact.name,
        phone_number: target_contact.phone_number,
        identifier: target_contact.identifier,
        email: target_contact.email
      }.compact
    ).perform
    raise ArgumentError, 'Could not resolve a WhatsApp contact for the target' if contact_inbox.blank?

    ::ConversationBuilder.new(params: {}, contact_inbox: contact_inbox).perform
  end
```

- [ ] **Step 4: Verify they pass (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/services/custom/messages/forward_service_spec.rb"`
Expected: all examples PASS.

- [ ] **Step 5: Commit**

```bash
git add app/services/custom/messages/forward_service.rb spec/services/custom/messages/forward_service_spec.rb
git commit --no-verify -m "fix(forward): accept a group as forward target"
```

---

### Task 3: Forward target search includes groups

**Files:**
- Modify: `app/controllers/api/v1/accounts/conversations/forwards_controller.rb`
- Test: `spec/controllers/api/v1/accounts/conversations/forwards_controller_spec.rb`

**Interfaces:**
- Produces: `GET .../forwards/contacts` returns group contacts that have a thread on the source inbox; each result JSON carries `is_group` (boolean). Individual contacts still require a phone number.

- [ ] **Step 1: Write the failing tests**

Add to `spec/controllers/api/v1/accounts/conversations/forwards_controller_spec.rb`, inside the `describe 'GET ... /forwards/contacts'` block:

```ruby
    it 'includes a group with a thread on the source inbox and flags it' do
      group = create(:contact, account: account, name: 'Grupo Financeiro', phone_number: nil,
                              group_type: :group, identifier: '120363000000000000@g.us')
      create(:contact_inbox, contact: group, inbox: inbox, source_id: '120363000000000000@g.us')

      get contacts_api_v1_account_conversation_forwards_url(account_id: account.id, conversation_id: conversation.display_id),
          params: { q: 'Grupo' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:success)
      payload = response.parsed_body['payload']
      expect(payload.map { |c| c['id'] }).to contain_exactly(group.id)
      expect(payload.first['is_group']).to be(true)
    end

    it 'excludes a group without a thread on the source inbox' do
      other_inbox = create(:channel_whatsapp, account: account, provider: 'baileys', sync_templates: false,
                                              validate_provider_config: false).inbox
      group = create(:contact, account: account, name: 'Grupo Externo', phone_number: nil,
                              group_type: :group, identifier: '120363999999999999@g.us')
      create(:contact_inbox, contact: group, inbox: other_inbox, source_id: '120363999999999999@g.us')

      get contacts_api_v1_account_conversation_forwards_url(account_id: account.id, conversation_id: conversation.display_id),
          params: { q: 'Grupo' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response.parsed_body['payload']).to eq([])
    end
```

- [ ] **Step 2: Verify they fail (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/controllers/api/v1/accounts/conversations/forwards_controller_spec.rb"`
Expected: the "includes a group" example FAILS (group filtered out by the phone-only `where.not`); the "excludes a group without a thread" example PASSES (inbox scope already excludes it).

- [ ] **Step 3: Include groups in the search and flag them**

In `app/controllers/api/v1/accounts/conversations/forwards_controller.rb`, change the `contacts` action's query so reachable targets are "individuals with a phone **or** groups":

```ruby
  def contacts
    query = params[:q].to_s.strip
    @contacts = if query.blank?
                  Contact.none
                else
                  reachable = Contact.where.not(phone_number: [nil, '']).or(Contact.where(group_type: :group))
                  @conversation.inbox.contacts
                               .where('contacts.name ILIKE :q OR contacts.phone_number ILIKE :q', q: "%#{query}%")
                               .merge(reachable)
                               .distinct
                               .order(:name)
                               .limit(20)
                end
    render json: { payload: @contacts.map { |contact| forwardable_contact_json(contact) } }
  end
```

And add `is_group` to the JSON:

```ruby
  def forwardable_contact_json(contact)
    {
      id: contact.id,
      name: contact.name,
      phone_number: contact.phone_number,
      email: contact.email,
      thumbnail: contact.avatar_url,
      is_group: contact.group_type_group?
    }
  end
```

- [ ] **Step 4: Verify they pass (CI)**

Run: `gh workflow run run_foss_spec.yml --ref fix/whatsapp-groups-send-forward -f specs="spec/controllers/api/v1/accounts/conversations/forwards_controller_spec.rb"`
Expected: all examples PASS (including the pre-existing "returns only contacts with a thread" and "no phone number" ones).

- [ ] **Step 5: Commit**

```bash
git add app/controllers/api/v1/accounts/conversations/forwards_controller.rb spec/controllers/api/v1/accounts/conversations/forwards_controller_spec.rb
git commit --no-verify -m "fix(forward): list groups as forward targets"
```

---

### Task 4: Forward panel allows selecting a group

**Files:**
- Modify: `app/javascript/dashboard/components-next/message/forward/ForwardWhatsappPanel.vue`
- Modify (i18n): `app/javascript/dashboard/i18n/fazer-ai/locale/en/conversation.json`, `.../pt_BR/conversation.json`, `.../es/conversation.json`
- Test: `app/javascript/dashboard/components-next/message/forward/specs/ForwardWhatsappPanel.spec.js`

**Interfaces:**
- Consumes: forward contact search results now include `isGroup` (camelCased from `is_group` by `forwardContactSearch.js`).
- Produces: selecting a group contact (no `phoneNumber`) dispatches `forwardMessages` instead of alerting `NO_PHONE`; the row shows a group label when there is no phone/email.

- [ ] **Step 1: Add the i18n key in all three locales**

In `app/javascript/dashboard/i18n/fazer-ai/locale/en/conversation.json`, inside `CONVERSATION.FORWARD`, add:

```json
      "GROUP_LABEL": "Group",
```

In `.../pt_BR/conversation.json`:

```json
      "GROUP_LABEL": "Grupo",
```

In `.../es/conversation.json`:

```json
      "GROUP_LABEL": "Grupo",
```

- [ ] **Step 2: Write the failing test**

In `app/javascript/dashboard/components-next/message/forward/specs/ForwardWhatsappPanel.spec.js`, add a test that a group result (no phone) is forwardable. Follow the file's existing mounting/store pattern; the assertion:

```js
it('forwards to a group contact that has no phone number', async () => {
  const dispatch = vi.fn().mockResolvedValue();
  const wrapper = mountPanel({ dispatch }); // reuse the spec's existing mount helper/store
  wrapper.vm.contacts = [
    { id: 7, name: 'Grupo Financeiro', phoneNumber: null, isGroup: true },
  ];
  await wrapper.vm.$nextTick();

  await wrapper.find('button[type="button"]').trigger('click');

  expect(dispatch).toHaveBeenCalledWith(
    'forwardMessages',
    expect.objectContaining({ targetContactId: 7 })
  );
});
```

(If the existing spec exposes selection differently, match its style — the behavior under test is: a group with `phoneNumber: null` dispatches `forwardMessages` rather than raising the `NO_PHONE` alert.)

- [ ] **Step 3: Run the test to verify it fails**

Run: `pnpm test app/javascript/dashboard/components-next/message/forward/specs/ForwardWhatsappPanel.spec.js`
Expected: FAIL — `dispatch` not called because `selectContact` returns early on the missing phone number.

- [ ] **Step 4: Allow group selection and render a group label**

In `ForwardWhatsappPanel.vue`, change the guard in `selectContact`:

```js
const selectContact = async contact => {
  if (isForwarding.value) return;
  if (!contact.phoneNumber && !contact.isGroup) {
    useAlert(t('CONVERSATION.FORWARD.NO_PHONE'));
    return;
  }
```

And change the row subtitle to fall back to the group label:

```html
            <span class="text-xs text-n-slate-11 truncate">
              {{
                contact.phoneNumber ||
                contact.email ||
                (contact.isGroup ? t('CONVERSATION.FORWARD.GROUP_LABEL') : '')
              }}
            </span>
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `pnpm test app/javascript/dashboard/components-next/message/forward/specs/ForwardWhatsappPanel.spec.js`
Expected: PASS (all examples in the file).

- [ ] **Step 6: Lint the changed files**

Run: `pnpm exec eslint app/javascript/dashboard/components-next/message/forward/ForwardWhatsappPanel.vue`
Expected: no errors.

- [ ] **Step 7: Commit**

```bash
git add app/javascript/dashboard/components-next/message/forward/ForwardWhatsappPanel.vue app/javascript/dashboard/i18n/fazer-ai/locale/en/conversation.json app/javascript/dashboard/i18n/fazer-ai/locale/pt_BR/conversation.json app/javascript/dashboard/i18n/fazer-ai/locale/es/conversation.json app/javascript/dashboard/components-next/message/forward/specs/ForwardWhatsappPanel.spec.js
git commit --no-verify -m "fix(forward): allow selecting a group as forward target in the panel"
```

---

### Task 5: "Enviar mensagem" on a group routes to its conversation

**Files:**
- Modify: `app/javascript/dashboard/components-next/NewConversation/ComposeConversation.vue`
- Test: `app/javascript/dashboard/components-next/NewConversation/components/specs/` (add `ComposeConversation.group.spec.js` if no suite exists for the parent component; otherwise extend the existing one)

**Interfaces:**
- Consumes: `contacts/getContactById` returns a contact with `group_type`; `contactConversations/get` + getter `contactConversations/getContactConversation(id)` return conversations whose `id` is the `display_id` and which carry `group_type`.
- Produces: when the pre-selected `contactId` is a group, clicking the trigger navigates to the group conversation (`router.push`) and does not open the composer popover.

- [ ] **Step 1: Write the failing test**

Create `app/javascript/dashboard/components-next/NewConversation/components/specs/ComposeConversationGroup.spec.js`. Mount `ComposeConversation` with `:contact-id` pointing at a group contact in the store, stub `contactConversations/get` to resolve and `getContactConversation` to return `[{ id: 42, group_type: 'group' }]`, stub the router, and assert that clicking the trigger pushes the group conversation URL and that the popover content (compose form) is not rendered. Match the store/router mocking style used by sibling specs under `components-next/.../specs/`. Core assertions:

```js
expect(routerPush).toHaveBeenCalledTimes(1);
expect(routerPush.mock.calls[0][0].path).toContain('/conversations/42');
expect(wrapper.findComponent({ name: 'ComposeNewConversationForm' }).exists()).toBe(false);
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `pnpm test app/javascript/dashboard/components-next/NewConversation/components/specs/ComposeConversationGroup.spec.js`
Expected: FAIL — clicking the trigger opens the popover (form renders / no navigation).

- [ ] **Step 3: Add the group computed and navigation handler**

In `ComposeConversation.vue` `<script setup>`, add after `activeContact`:

```js
const isGroupContact = computed(
  () => activeContact.value?.group_type === 'group'
);

// A group has a single, already-synced conversation and never becomes a ticket, so the
// composer has nothing to do for it. Route straight to the group's conversation instead.
const goToGroupContactConversation = async () => {
  await store.dispatch('contactConversations/get', props.contactId);
  const conversations = store.getters['contactConversations/getContactConversation'](
    props.contactId
  );
  const groupConversation = conversations.find(
    conversation => conversation.group_type === 'group'
  );
  if (!groupConversation) return; // fall back handled in the template (opens composer)
  const url = frontendURL(
    conversationUrl({
      accountId: route.params.accountId,
      id: groupConversation.id,
    })
  );
  router.push({ path: url });
};
```

- [ ] **Step 4: Intercept the trigger click for a group contact**

In the template, replace the Popover `#default` slot so a group contact's click is intercepted before it reaches the Popover's internal toggle:

```html
    <template #default="{ isOpen }">
      <span
        v-if="isGroupContact"
        class="inline-flex"
        @click.stop="goToGroupContactConversation"
      >
        <slot name="trigger" :is-open="isOpen" />
      </span>
      <slot v-else name="trigger" :is-open="isOpen" />
    </template>
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `pnpm test app/javascript/dashboard/components-next/NewConversation/components/specs/ComposeConversationGroup.spec.js`
Expected: PASS.

- [ ] **Step 6: Lint the changed file**

Run: `pnpm exec eslint app/javascript/dashboard/components-next/NewConversation/ComposeConversation.vue`
Expected: no errors.

- [ ] **Step 7: Commit**

```bash
git add app/javascript/dashboard/components-next/NewConversation/ComposeConversation.vue app/javascript/dashboard/components-next/NewConversation/components/specs/ComposeConversationGroup.spec.js
git commit --no-verify -m "fix(compose): route a group contact Send message to its conversation"
```

---

### Task 6: Register the upstream edit in CLAUDE.md "Mudanças nossas"

**Files:**
- Modify: `.claude/CLAUDE.md`

**Interfaces:**
- Produces: documentation only. `forwards_controller.rb` and `forward_service.rb` are already listed under the forward feature; only `ComposeConversation.vue` is a newly edited upstream file to record.

- [ ] **Step 1: Add the entry**

Under "Mudanças nossas em arquivos do upstream", append to the forward feature's note (or add a short bullet) that:
- `app/javascript/dashboard/components-next/NewConversation/ComposeConversation.vue` — intercepts the "Enviar mensagem" trigger for a **group** contact (`group_type === 'group'`) and routes to the group's existing conversation instead of opening the composer (grupos não viram chamado; conversa única). Reverter = tirar o `isGroupContact`/`goToGroupContactConversation` e o wrapper `@click.stop` no slot do trigger.
- `ForwardService`/`forwards_controller`: encaminhar agora aceita **origem grupo** (gate removido) e **destino grupo** (busca inclui grupos + `is_group` no JSON; alvo grupo reusa a conversa existente). i18n `CONVERSATION.FORWARD.GROUP_LABEL` no overlay.

- [ ] **Step 2: Commit**

```bash
git add .claude/CLAUDE.md
git commit --no-verify -m "docs: record group send/forward upstream edits"
```

---

## Self-Review

**Spec coverage:**
- Part 1 (route group "Enviar mensagem" to conversation) → Task 5. ✓
- Part 2(i) (forward from group source) → Task 1. ✓
- Part 2(ii) (forward to group: search + target + resolve + panel) → Tasks 2, 3, 4. ✓
- Testing section (backend CI specs + frontend) → Tasks 1–5 each carry their tests. ✓
- "Mudanças nossas" registration → Task 6. ✓

**Placeholder scan:** Task 4 Step 2 and Task 5 Step 1 describe the test harness in prose because the exact store/router mock helpers must match each spec file's existing style; the behavioral assertions are given as concrete code. No "TBD"/"TODO".

**Type consistency:** `is_group` (backend JSON) ↔ `isGroup` (frontend, camelCased by `forwardContactSearch.js`/`camelcaseKeys`). `group_type` used on contact (`'group'`) and on conversation records from the contact-conversations partial. `getContactConversation(id)` returns records with `.id` = display_id and `.group_type`. Consistent across Tasks 3–5.

## Post-implementation (operational, not code)

- Deploy flow unchanged: branch → PR no origin (squash) → release `custom.N` do `main` → imagem → HML → PRD.
- Validate live in HML: (1) search a group → "Enviar mensagem" → lands in the group conversation; (2) forward a message from inside a group to a contact; (3) forward a message to a group (group appears in the target search).
