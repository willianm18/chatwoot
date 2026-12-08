# Dedup Imported WhatsApp History — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a fork tool that deletes imported WhatsApp-history messages which duplicate an original (non-imported) message of the same contact, while preserving genuinely unique imported history.

**Architecture:** A plain service object `Custom::ImportedHistoryDedup` classifies each imported message of an account as *duplicate* (an original twin exists: same contact, same direction, within ±60 s, equal normalized text or both media) or *orphan* (no twin), deletes the duplicates only when `apply: true`, and returns the id lists. A thin rake task under `lib/tasks/custom/` wraps it, dry-run by default. Spec drives it via FactoryBot.

**Tech Stack:** Ruby, Rails 7, ActiveRecord, RSpec, FactoryBot. No new gems.

**Spec:** `docs/superpowers/specs/2026-10-26-dedup-imported-history-design.md`

## Global Constraints

- Work on a branch `feat/dedup-imported-history` off `main` — **never commit to `main`** (`.claude/CLAUDE.md`).
- Fork code is marked with the `custom` namespace: service under `app/services/custom/`, rake under `lib/tasks/custom/` (`.claude/CLAUDE.md`).
- Reuse the canonical imported-message predicate `Import::IMPORTED_SQL` (`app/services/import.rb:19`). Do not hand-roll a new `content_attributes` JSON query — this constant is the upstream helper and already unwraps the legacy double-encoded `content_attributes`.
- No raw SQL beyond that constant; express everything else in ActiveRecord (`AGENTS.md`).
- Commit messages: Conventional Commits, English, **no reference to Claude** (`AGENTS.md`).
- RuboCop: 150-char max line length.
- `content_attributes` is a `store ..., coder: JSON` column, so in Ruby `message.content_attributes` returns a Hash. The factory writes it double-encoded exactly like production, so every spec here exercises the real storage shape.

---

### Task 1: Service with text classification (dry-run only)

**Files:**
- Create: `app/services/custom/imported_history_dedup.rb`
- Test: `spec/services/custom/imported_history_dedup_spec.rb`

**Interfaces:**
- Consumes: `Import::IMPORTED_SQL` (String constant), `Account#messages`, `Message#content_attributes`, `Message#message_type` enum (`incoming`/`outgoing`), `Conversation#contact_id`.
- Produces: `Custom::ImportedHistoryDedup.new(account:, window_seconds: 60, apply: false)` with `#perform` returning `Result = Struct.new(:duplicate_ids, :orphan_ids, :deleted, keyword_init: true)`. `duplicate_ids`/`orphan_ids` are `Array<Integer>` of message ids; `deleted` is `Integer` (0 in dry-run).

- [ ] **Step 1: Write the failing test**

```ruby
# spec/services/custom/imported_history_dedup_spec.rb
require 'rails_helper'

RSpec.describe Custom::ImportedHistoryDedup do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:original_conv) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:dump_conv) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:base) { Time.zone.local(2026, 10, 20, 12, 0, 0) }

  it 'marks an imported text message as duplicate when an original twin exists, stripping the signature prefix' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :outgoing, content: 'Bom dia Sirlei, tudo bom?', created_at: base)
    dup = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                           message_type: :outgoing, content: "*Pedro Henrique*:\nBom dia Sirlei, tudo bom?",
                           content_attributes: { imported: true }, created_at: base + 3.seconds)

    result = described_class.new(account: account).perform

    expect(result.duplicate_ids).to contain_exactly(dup.id)
    expect(result.orphan_ids).to be_empty
  end

  it 'keeps an imported text message whose text differs from every candidate' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :incoming, content: 'Deve ser mãos de obra', created_at: base)
    orphan = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                              message_type: :incoming, content: 'Deve ser as mãos de obra',
                              content_attributes: { imported: true }, created_at: base + 2.seconds)

    result = described_class.new(account: account).perform

    expect(result.orphan_ids).to contain_exactly(orphan.id)
    expect(result.duplicate_ids).to be_empty
  end

  it 'keeps an imported message whose only twin is outside the ±60 s window' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :incoming, content: 'Oi', created_at: base)
    orphan = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                              message_type: :incoming, content: 'Oi',
                              content_attributes: { imported: true }, created_at: base + 61.seconds)

    expect(described_class.new(account: account).perform.orphan_ids).to contain_exactly(orphan.id)
  end

  it 'does not match a twin of the opposite direction' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :incoming, content: 'Oi', created_at: base)
    orphan = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                              message_type: :outgoing, content: 'Oi',
                              content_attributes: { imported: true }, created_at: base + 1.second)

    expect(described_class.new(account: account).perform.orphan_ids).to contain_exactly(orphan.id)
  end

  it 'does not delete anything in dry-run (the default)' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :outgoing, content: 'Oi', created_at: base)
    dup = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                           message_type: :outgoing, content: 'Oi',
                           content_attributes: { imported: true }, created_at: base + 1.second)

    result = described_class.new(account: account).perform

    expect(result.deleted).to eq(0)
    expect(Message.exists?(dup.id)).to be(true)
  end
end
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb`
Expected: FAIL with `uninitialized constant Custom::ImportedHistoryDedup` (or `Custom`).

- [ ] **Step 3: Write the minimal implementation (text branch + dry-run)**

```ruby
# app/services/custom/imported_history_dedup.rb
module Custom
  # Removes imported WhatsApp-history messages that duplicate an original (non-imported) message
  # of the same contact, keeping genuinely unique imported history (orphans) in place.
  # See docs/superpowers/specs/2026-10-26-dedup-imported-history-design.md
  class ImportedHistoryDedup
    # The WhatsApp signature prefix an imported outgoing message carries ("*Agent Name*:\n"),
    # stripped before comparing with the original, which was stored without it.
    SIGNATURE_PREFIX = /\A\*[^\n]*\*:[ \t]*\r?\n/

    Result = Struct.new(:duplicate_ids, :orphan_ids, :deleted, keyword_init: true)

    def initialize(account:, window_seconds: 60, apply: false)
      @account = account
      @window = window_seconds.seconds
      @apply = apply
    end

    def perform
      duplicate_ids = []
      orphan_ids = []

      imported_by_contact.each do |contact_id, imported|
        originals = originals_for(contact_id)
        imported.each do |message|
          (duplicate?(message, originals) ? duplicate_ids : orphan_ids) << message.id
        end
      end

      Result.new(duplicate_ids: duplicate_ids, orphan_ids: orphan_ids, deleted: delete_duplicates(duplicate_ids))
    end

    private

    attr_reader :account, :window, :apply

    def imported_by_contact
      account.messages
             .where(message_type: %i[incoming outgoing])
             .where(Import::IMPORTED_SQL)
             .includes(:conversation, :attachments)
             .group_by { |message| message.conversation.contact_id }
    end

    def originals_for(contact_id)
      account.messages
             .where(message_type: %i[incoming outgoing])
             .where.not(Import::IMPORTED_SQL)
             .joins(:conversation).where(conversations: { contact_id: contact_id })
             .includes(:attachments)
             .to_a
    end

    def duplicate?(message, originals)
      window_range = (message.created_at - window)..(message.created_at + window)
      candidates = originals.select do |original|
        original.message_type == message.message_type && window_range.cover?(original.created_at)
      end
      return false if candidates.empty?

      text = normalize(message.content)
      text.present? && candidates.any? { |original| normalize(original.content) == text }
    end

    def normalize(content)
      content.to_s.sub(SIGNATURE_PREFIX, '').strip
    end

    def delete_duplicates(_duplicate_ids)
      0
    end
  end
end
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb`
Expected: PASS (5 examples).

- [ ] **Step 5: Lint and commit**

```bash
git switch -c feat/dedup-imported-history   # first task only; skip if the branch already exists
bundle exec rubocop app/services/custom/imported_history_dedup.rb spec/services/custom/imported_history_dedup_spec.rb -a
git add app/services/custom/imported_history_dedup.rb spec/services/custom/imported_history_dedup_spec.rb docs/superpowers
git commit -m "feat(custom): classify imported history duplicates by text"
```

---

### Task 2: Media classification

**Files:**
- Modify: `app/services/custom/imported_history_dedup.rb`
- Test: `spec/services/custom/imported_history_dedup_spec.rb`

**Interfaces:**
- Consumes: `Message#attachments` (`has_many`), the `:with_attachment` message factory trait, `content_attributes['history_media']`.
- Produces: unchanged public interface; `duplicate?` now also matches media (imported row with `history_media: true` against any in-window same-direction original that has an attachment).

- [ ] **Step 1: Write the failing tests**

```ruby
# add inside RSpec.describe Custom::ImportedHistoryDedup
  it 'marks imported media as duplicate when an in-window original has an attachment' do
    create(:message, :with_attachment, account: account, inbox: inbox, conversation: original_conv,
                                       message_type: :incoming, content: '', created_at: base)
    dup = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                           message_type: :incoming, content: '',
                           content_attributes: { imported: true, history_media: true }, created_at: base + 2.seconds)

    expect(described_class.new(account: account).perform.duplicate_ids).to contain_exactly(dup.id)
  end

  it 'keeps imported media when no in-window original carries an attachment' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :incoming, content: 'nota', created_at: base)
    orphan = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                              message_type: :incoming, content: '',
                              content_attributes: { imported: true, history_media: true }, created_at: base + 2.seconds)

    expect(described_class.new(account: account).perform.orphan_ids).to contain_exactly(orphan.id)
  end
```

- [ ] **Step 2: Run the new tests to verify they fail**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb -e media`
Expected: the "marks imported media as duplicate" example FAILS (the text branch finds no text match, so it is judged orphan).

- [ ] **Step 3: Add the media branch**

Replace `duplicate?` and add `media?`:

```ruby
    def duplicate?(message, originals)
      window_range = (message.created_at - window)..(message.created_at + window)
      candidates = originals.select do |original|
        original.message_type == message.message_type && window_range.cover?(original.created_at)
      end
      return false if candidates.empty?

      if media?(message)
        candidates.any? { |original| original.attachments.any? }
      else
        text = normalize(message.content)
        text.present? && candidates.any? { |original| normalize(original.content) == text }
      end
    end

    def media?(message)
      ActiveModel::Type::Boolean.new.cast(message.content_attributes['history_media'])
    end
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb`
Expected: PASS (7 examples).

- [ ] **Step 5: Lint and commit**

```bash
bundle exec rubocop app/services/custom/imported_history_dedup.rb -a
git add app/services/custom/imported_history_dedup.rb spec/services/custom/imported_history_dedup_spec.rb
git commit -m "feat(custom): match imported media duplicates by attachment"
```

---

### Task 3: Apply (deletion) and idempotence

**Files:**
- Modify: `app/services/custom/imported_history_dedup.rb`
- Test: `spec/services/custom/imported_history_dedup_spec.rb`

**Interfaces:**
- Consumes: `ActiveRecord::Base.transaction`, `Account#messages`, `ActiveRecord::Relation#delete_all`.
- Produces: with `apply: true`, `#perform` deletes the duplicate rows (originals and orphans untouched) and sets `deleted` to the count; a second run returns `deleted: 0` and empty `duplicate_ids`.

- [ ] **Step 1: Write the failing tests**

```ruby
# add inside RSpec.describe Custom::ImportedHistoryDedup
  it 'deletes duplicates and keeps originals and orphans when apply is true' do
    original = create(:message, account: account, inbox: inbox, conversation: original_conv,
                                message_type: :outgoing, content: 'Oi', created_at: base)
    dup = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                           message_type: :outgoing, content: 'Oi',
                           content_attributes: { imported: true }, created_at: base + 1.second)
    orphan = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                              message_type: :incoming, content: 'história única',
                              content_attributes: { imported: true }, created_at: base - 1.hour)

    result = described_class.new(account: account, apply: true).perform

    expect(result.deleted).to eq(1)
    expect(Message.exists?(dup.id)).to be(false)
    expect(Message.exists?(original.id)).to be(true)
    expect(Message.exists?(orphan.id)).to be(true)
  end

  it 'is a no-op on a second apply run' do
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :outgoing, content: 'Oi', created_at: base)
    create(:message, account: account, inbox: inbox, conversation: dump_conv,
                     message_type: :outgoing, content: 'Oi',
                     content_attributes: { imported: true }, created_at: base + 1.second)

    described_class.new(account: account, apply: true).perform
    result = described_class.new(account: account, apply: true).perform

    expect(result.deleted).to eq(0)
    expect(result.duplicate_ids).to be_empty
  end
```

- [ ] **Step 2: Run the new tests to verify they fail**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb -e apply`
Expected: FAIL — "deletes duplicates" expects `deleted` 1 but gets 0, and `dup` still exists.

- [ ] **Step 3: Implement deletion**

Replace `delete_duplicates`:

```ruby
    def delete_duplicates(duplicate_ids)
      return 0 if !apply || duplicate_ids.empty?

      ActiveRecord::Base.transaction do
        account.messages.where(id: duplicate_ids).delete_all
      end
    end
```

- [ ] **Step 4: Run the full spec to verify it passes**

Run: `bundle exec rspec spec/services/custom/imported_history_dedup_spec.rb`
Expected: PASS (9 examples).

- [ ] **Step 5: Lint and commit**

```bash
bundle exec rubocop app/services/custom/imported_history_dedup.rb -a
git add app/services/custom/imported_history_dedup.rb spec/services/custom/imported_history_dedup_spec.rb
git commit -m "feat(custom): delete imported duplicates on apply"
```

---

### Task 4: Rake wrapper

**Files:**
- Create: `lib/tasks/custom/imported_history_dedup.rake`
- Test: `spec/lib/tasks/custom/imported_history_dedup_spec.rb`

**Interfaces:**
- Consumes: `Custom::ImportedHistoryDedup`, `Account.find`, `Conversation#display_id`.
- Produces: rake task `custom:imported_history_dedup[ACCOUNT_ID]` (dry-run) / `custom:imported_history_dedup[ACCOUNT_ID,apply]` (delete), printing totals and, in dry-run, a per-conversation breakdown.

- [ ] **Step 1: Write the failing test**

```ruby
# spec/lib/tasks/custom/imported_history_dedup_spec.rb
require 'rake'
require 'rails_helper'

RSpec.describe Rake::Task do
  subject(:task) { described_class['custom:imported_history_dedup'] }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:original_conv) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:dump_conv) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:base) { Time.zone.local(2026, 10, 20, 12, 0, 0) }

  before do
    described_class.clear
    Chatwoot::Application.load_tasks
    create(:message, account: account, inbox: inbox, conversation: original_conv,
                     message_type: :outgoing, content: 'Oi', created_at: base)
    @dup = create(:message, account: account, inbox: inbox, conversation: dump_conv,
                            message_type: :outgoing, content: 'Oi',
                            content_attributes: { imported: true }, created_at: base + 1.second)
  end

  it 'runs dry-run by default and deletes nothing' do
    expect { task.invoke(account.id.to_s) }.to output(/DRY-RUN/).to_stdout
    expect(Message.exists?(@dup.id)).to be(true)
  end

  it 'deletes duplicates when the mode argument is apply' do
    task.invoke(account.id.to_s, 'apply')
    expect(Message.exists?(@dup.id)).to be(false)
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bundle exec rspec spec/lib/tasks/custom/imported_history_dedup_spec.rb`
Expected: FAIL with `Don't know how to build task 'custom:imported_history_dedup'`.

- [ ] **Step 3: Write the rake task**

```ruby
# lib/tasks/custom/imported_history_dedup.rake
namespace :custom do
  desc 'Dedup imported WhatsApp history. Dry-run by default; pass "apply" to delete. ' \
       'Usage: bundle exec rails "custom:imported_history_dedup[ACCOUNT_ID]" or [ACCOUNT_ID,apply]'
  task :imported_history_dedup, %i[account_id mode] => :environment do |_task, args|
    account = Account.find(args[:account_id])
    apply = args[:mode].to_s == 'apply'

    result = Custom::ImportedHistoryDedup.new(account: account, apply: apply).perform

    puts "== Imported history dedup — account #{account.id} — #{apply ? 'APPLY' : 'DRY-RUN'} =="
    puts "Duplicates (removable): #{result.duplicate_ids.size}"
    puts "Orphans (kept):         #{result.orphan_ids.size}"
    puts "Deleted this run:       #{result.deleted}"

    next if apply

    duplicate_ids = result.duplicate_ids.to_set
    by_conversation = Message.where(id: result.duplicate_ids + result.orphan_ids)
                             .includes(:conversation)
                             .group_by { |message| message.conversation.display_id }
    puts '-- by conversation (display_id: removable / kept) --'
    by_conversation.sort_by(&:first).each do |display_id, messages|
      removable = messages.count { |message| duplicate_ids.include?(message.id) }
      puts "  #{display_id}: #{removable} / #{messages.size - removable}"
    end
  end
end
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bundle exec rspec spec/lib/tasks/custom/imported_history_dedup_spec.rb`
Expected: PASS (2 examples).

- [ ] **Step 5: Lint and commit**

```bash
bundle exec rubocop lib/tasks/custom/imported_history_dedup.rake spec/lib/tasks/custom/imported_history_dedup_spec.rb -a
git add lib/tasks/custom/imported_history_dedup.rake spec/lib/tasks/custom/imported_history_dedup_spec.rb
git commit -m "feat(custom): add imported history dedup rake task"
```

---

## Running against production (operational, after merge/review)

Not part of the TDD tasks. The dry-run is read-only and needs no rebuild:

1. Copy the two files into the running rails container under the app path:
   ```bash
   docker cp app/services/custom/imported_history_dedup.rb <rails_container>:/app/app/services/custom/imported_history_dedup.rb
   docker cp lib/tasks/custom/imported_history_dedup.rake <rails_container>:/app/lib/tasks/custom/imported_history_dedup.rake
   ```
2. Dry-run and read the report:
   ```bash
   docker exec <rails_container> bundle exec rails "custom:imported_history_dedup[2]"
   ```
   Expect ~168 removable / ~80 kept across display_ids 589, 591, 595, 603.
3. Only after a `pg_dump` (+ attachments) and an explicit go-ahead, apply:
   ```bash
   docker exec <rails_container> bundle exec rails "custom:imported_history_dedup[2,apply]"
   ```

(The permanent path is merging the branch and deploying the fork image; the `docker cp` is only to run it now without a rebuild.)

## Self-Review

- **Spec coverage:** separator via `Import::IMPORTED_SQL` (T1); text classification + signature strip + ±60 s + direction (T1); media classification (T2); orphan preserved for text and media (T1/T2); no `source_id` transfer (intentionally absent); dry-run default (T1); explicit apply in a transaction (T3); idempotence (T3); rake wrapper + per-conversation report (T4); production run (Operational section). All covered.
- **Placeholder scan:** none — every step carries real code/commands.
- **Type consistency:** `Result(:duplicate_ids, :orphan_ids, :deleted)` and `new(account:, window_seconds:, apply:)` are identical across T1–T4; `duplicate?`, `normalize`, `media?`, `delete_duplicates` names stable from the task that introduces them.
