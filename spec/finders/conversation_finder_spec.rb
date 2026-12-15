require 'rails_helper'

describe ConversationFinder do
  subject(:conversation_finder) { described_class.new(user_1, params) }

  let!(:account) { create(:account) }
  let!(:user_1) { create(:user, account: account) }
  let!(:user_2) { create(:user, account: account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let!(:contact_inbox) { create(:contact_inbox, inbox: inbox, source_id: 'testing_source_id') }
  let!(:restricted_inbox) { create(:inbox, account: account) }

  before do
    create(:inbox_member, user: user_1, inbox: inbox)
    create(:inbox_member, user: user_2, inbox: inbox)
    create(:conversation, account: account, inbox: inbox, assignee: user_1)
    create(:conversation, account: account, inbox: inbox, assignee: user_1)
    create(:conversation, account: account, inbox: inbox, assignee: user_1, status: 'resolved')
    create(:conversation, account: account, inbox: inbox, assignee: user_2, contact_inbox: contact_inbox)
    # unassigned conversation
    create(:conversation, account: account, inbox: inbox)
    Current.account = account
  end

  describe '#perform' do
    context 'with status' do
      let(:params) { { status: 'open', assignee_type: 'me' } }

      it 'filter conversations by status' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 2
      end
    end

    context 'with inbox' do
      let!(:restricted_conversation) { create(:conversation, account: account, inbox_id: restricted_inbox.id) }

      it 'returns conversation from any inbox if its admin' do
        params = { inbox_id: restricted_inbox.id }
        result = described_class.new(admin, params).perform

        expect(result[:conversations].map(&:id)).to include(restricted_conversation.id)
      end

      it 'returns conversation from inbox if agent is its member' do
        params = { inbox_id: restricted_inbox.id }
        create(:inbox_member, user: user_1, inbox: restricted_inbox)
        result = described_class.new(user_1, params).perform

        expect(result[:conversations].map(&:id)).to include(restricted_conversation.id)
      end

      it 'does not return conversations from inboxes where agent is not a member' do
        params = { inbox_id: restricted_inbox.id }
        result = described_class.new(user_1, params).perform

        expect(result[:conversations].map(&:id)).not_to include(restricted_conversation.id)
      end

      it 'returns only the conversations from the inbox if inbox_id filter is passed' do
        conversation = create(:conversation, account: account, inbox_id: inbox.id)
        params = { inbox_id: restricted_inbox.id }
        result = described_class.new(admin, params).perform

        conversation_ids = result[:conversations].map(&:id)
        expect(conversation_ids).not_to include(conversation.id)
        expect(conversation_ids).to include(restricted_conversation.id)
      end

      it 'counts nothing when the agent cannot access the inbox' do
        result = described_class.new(user_1, { inbox_id: restricted_inbox.id }).perform_meta_only

        expect(result[:count]).to eq(mine_count: 0, assigned_count: 0, unassigned_count: 0, all_count: 0, archived_count: 0)
      end
    end

    context 'with assignee_type all' do
      let(:params) { { assignee_type: 'all' } }

      it 'filter conversations by assignee type all' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 4
      end
    end

    context 'with assignee_type unassigned' do
      let(:params) { { assignee_type: 'unassigned' } }
      let!(:agent_bot_conversation) do
        create(:conversation, account: account, inbox: inbox, ai_assignee: create(:agent_bot, account: account))
      end

      it 'filter conversations by assignee type unassigned' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 1
        expect(result[:conversations]).not_to include(agent_bot_conversation)
      end
    end

    context 'with status all' do
      let(:params) { { status: 'all' } }

      it 'returns all conversations' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 5
      end
    end

    context 'with unread sort' do
      let(:params) { { status: 'open', sort_by: 'unread' } }

      it 'returns all conversations matching the selected status with the highest unread count first' do
        most_unread_conversation = create(:conversation, account: account, inbox: inbox,
                                                         agent_last_seen_at: 1.hour.ago)
        unread_conversation = create(:conversation, account: account, inbox: inbox,
                                                    agent_last_seen_at: 1.hour.ago)
        read_conversation = create(:conversation, account: account, inbox: inbox,
                                                  agent_last_seen_at: 1.minute.from_now)
        resolved_unread_conversation = create(:conversation, account: account, inbox: inbox, status: 'resolved',
                                                             agent_last_seen_at: 1.hour.ago)

        [most_unread_conversation, unread_conversation, read_conversation, resolved_unread_conversation].each do |conversation|
          create(:message, account: account, inbox: inbox, conversation: conversation,
                           message_type: :incoming, created_at: 5.minutes.ago)
        end
        create(:message, account: account, inbox: inbox, conversation: most_unread_conversation,
                         message_type: :incoming, created_at: 4.minutes.ago)
        resolved_unread_conversation.update!(status: 'resolved')
        read_conversation.update!(last_activity_at: 1.minute.from_now)
        unread_conversation.update!(last_activity_at: 2.minutes.from_now)

        result = conversation_finder.perform
        conversation_ids = result[:conversations].map(&:id)

        expect(conversation_ids).to include(most_unread_conversation.id, unread_conversation.id, read_conversation.id)
        expect(conversation_ids).not_to include(resolved_unread_conversation.id)
        expect(conversation_ids.index(most_unread_conversation.id)).to be < conversation_ids.index(unread_conversation.id)
        expect(conversation_ids.index(unread_conversation.id)).to be < conversation_ids.index(read_conversation.id)
      end

      it 'includes private incoming messages in unread counts used for ordering' do
        private_unread_conversation = create(:conversation, account: account, inbox: inbox,
                                                            agent_last_seen_at: 1.hour.ago)
        unread_conversation = create(:conversation, account: account, inbox: inbox,
                                                    agent_last_seen_at: 1.hour.ago)
        read_conversation = create(:conversation, account: account, inbox: inbox,
                                                  agent_last_seen_at: 1.minute.from_now)

        2.times do
          create(:message, account: account, inbox: inbox, conversation: private_unread_conversation,
                           message_type: :incoming, private: true, created_at: 5.minutes.ago)
        end
        create(:message, account: account, inbox: inbox, conversation: unread_conversation,
                         message_type: :incoming, created_at: 5.minutes.ago)
        create(:message, account: account, inbox: inbox, conversation: read_conversation,
                         message_type: :incoming, created_at: 5.minutes.ago)
        private_unread_conversation.update!(last_activity_at: 10.minutes.ago)
        unread_conversation.update!(last_activity_at: 2.minutes.from_now)
        read_conversation.update!(last_activity_at: 1.minute.from_now)

        result = conversation_finder.perform
        conversation_ids = result[:conversations].map(&:id)

        expect(private_unread_conversation.unread_incoming_messages.count).to eq 2
        expect(conversation_ids.index(private_unread_conversation.id)).to be < conversation_ids.index(unread_conversation.id)
        expect(conversation_ids.index(unread_conversation.id)).to be < conversation_ids.index(read_conversation.id)
      end
    end

    context 'with assignee_type assigned' do
      let(:params) { { assignee_type: 'assigned' } }
      let!(:agent_bot_conversation) do
        create(:conversation, account: account, inbox: inbox, ai_assignee: create(:agent_bot, account: account))
      end

      it 'filter conversations by assignee type assigned' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 4
        expect(result[:conversations]).to include(agent_bot_conversation)
      end

      it 'returns the correct meta' do
        result = conversation_finder.perform
        expect(result[:count]).to eq({
                                       mine_count: 2,
                                       assigned_count: 4,
                                       unassigned_count: 1,
                                       all_count: 5,
                                       archived_count: 0
                                     })
      end
    end

    context 'with team' do
      let(:team) { create(:team, account: account) }
      let(:params) { { team_id: team.id } }

      it 'filter conversations by team' do
        create(:conversation, account: account, inbox: inbox, team: team)
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 1
      end
    end

    context 'with labels' do
      let(:params) { { labels: ['resolved'] } }

      it 'filter conversations by labels' do
        conversation = inbox.conversations.first
        conversation.update_labels('resolved')

        result = conversation_finder.perform
        expect(result[:conversations].length).to be 1
      end
    end

    context 'with source_id' do
      let(:params) { { source_id: 'testing_source_id' } }

      it 'filter conversations by source id' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 1
      end
    end

    context 'without source' do
      let(:params) { {} }

      it 'returns conversations with any source' do
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 4
      end
    end

    context 'with updated_within' do
      let(:params) { { updated_within: 20, assignee_type: 'unassigned', sort_by: 'created_at_asc' } }

      it 'filters based on params, sort order but returns all conversations without pagination with in time range' do
        # value of updated_within is in seconds
        # write spec based on that
        conversations = create_list(:conversation, 50, account: account,
                                                       inbox: inbox, assignee: nil,
                                                       updated_at: Time.now.utc - 30.seconds,
                                                       created_at: Time.now.utc - 30.seconds)
        # update updated_at of 27 conversations to be with in 20 seconds
        conversations[0..27].each do |conversation|
          conversation.update(updated_at: Time.now.utc - 10.seconds)
        end
        result = conversation_finder.perform
        # pagination is not applied
        # filters are applied
        # modified conversations + 1 conversation created during set up
        expect(result[:conversations].length).to be 29
        # ensure that the conversations are sorted by created_at
        expect(result[:conversations].first.created_at).to be < result[:conversations].last.created_at
      end
    end

    context 'with pinned conversations' do
      let(:params) { { status: 'all', assignee_type: 'all' } }
      let(:pinned_conversation) { inbox.conversations.order(:created_at).first }

      before do
        # Oldest conversation gets the oldest activity, so without a pin it always sorts last.
        conversations = inbox.conversations.order(:created_at).to_a
        conversations.each_with_index do |conversation, index|
          conversation.update_columns(last_activity_at: (conversations.length - index).minutes.ago) # rubocop:disable Rails/SkipsModelValidations
        end
        create(:conversation_pin, conversation: pinned_conversation, user: user_1, account: account)
      end

      it 'puts the pinned conversation first for the agent who pinned it' do
        result = described_class.new(user_1, params).perform

        expect(result[:conversations].first.id).to eq(pinned_conversation.id)
      end

      it 'keeps the default order for every other agent' do
        result = described_class.new(user_2, params).perform

        expect(result[:conversations].last.id).to eq(pinned_conversation.id)
      end

      it 'combines with the search and source_id filters, which select distinct rows' do
        Conversations::SortService::SORT_OPTIONS.each_key do |sort_by|
          expect { described_class.new(user_1, params.merge(q: 'hello', sort_by: sort_by)).perform[:conversations].to_a }
            .not_to raise_error, "failed for q with sort_by=#{sort_by}"
          expect do
            described_class.new(user_1, params.merge(source_id: 'testing_source_id', sort_by: sort_by)).perform[:conversations].to_a
          end.not_to raise_error, "failed for source_id with sort_by=#{sort_by}"
        end
      end

      it 'puts the pinned conversation first on every sort option' do
        Conversations::SortService::SORT_OPTIONS.each_key do |sort_by|
          result = described_class.new(user_1, params.merge(sort_by: sort_by)).perform

          expect(result[:conversations].first.id).to eq(pinned_conversation.id), "failed for sort_by=#{sort_by}"
        end
      end

      it 'puts the most recently pinned conversation on top' do
        latest_pinned = inbox.conversations.order(:created_at).last
        create(:conversation_pin, conversation: latest_pinned, user: user_1, account: account)

        result = described_class.new(user_1, params).perform

        expect(result[:conversations].map(&:id).first(2)).to eq([latest_pinned.id, pinned_conversation.id])
      end

      it 'does not change the conversation counts' do
        counts_with_pin = described_class.new(user_1, params).perform[:count]
        ConversationPin.destroy_all

        expect(described_class.new(user_1, params).perform[:count]).to eq(counts_with_pin)
      end

      it 'filters conversations by labels' do
        pinned_conversation.update_labels('resolved')

        result = described_class.new(user_1, params.merge(labels: ['resolved'])).perform

        expect(result[:conversations].map(&:id)).to eq([pinned_conversation.id])
      end

      it 'returns all conversations in range with updated_within' do
        result = described_class.new(user_1, params.merge(updated_within: 3600)).perform

        expect(result[:conversations].first.id).to eq(pinned_conversation.id)
        expect(result[:conversations].length).to eq(inbox.conversations.count)
      end
    end

    context 'with pagination' do
      let(:params) { { status: 'open', assignee_type: 'me', page: 1 } }

      it 'returns paginated conversations' do
        create_list(:conversation, 50, account: account, inbox: inbox, assignee: user_1)
        result = conversation_finder.perform
        expect(result[:conversations].length).to be 25
      end
    end

    context 'when paging through conversations that tie on every sort key' do
      let(:params) { { status: 'open', assignee_type: 'all' } }
      let(:page_size) { 5 }
      let(:tied_at) { Time.zone.parse('2026-01-01 12:00:00.123456') }

      before do
        allow(ENV).to receive(:fetch).and_call_original
        allow(ENV).to receive(:fetch).with('CONVERSATION_RESULTS_PER_PAGE', '25').and_return(page_size.to_s)
        create_list(:conversation, 18, account: account, inbox: inbox)
        # rubocop:disable Rails/SkipsModelValidations
        account.conversations.update_all(last_activity_at: tied_at, created_at: tied_at, waiting_since: tied_at, priority: nil,
                                         status: :open)
        # rubocop:enable Rails/SkipsModelValidations
      end

      it 'returns every conversation exactly once across the pages, for every sort option', :aggregate_failures do
        expected = account.conversations.pluck(:id).sort
        pages = (expected.length.to_f / page_size).ceil

        Conversations::SortService::SORT_OPTIONS.each_key do |sort_by|
          seen = (1..pages).flat_map do |page|
            described_class.new(user_1, params.merge(sort_by: sort_by, page: page)).perform[:conversations].map(&:id)
          end
          expect(seen.sort).to eq(expected), "sort_by=#{sort_by} returned #{seen.tally.select { |_, n| n > 1 }.keys} twice " \
                                             "and missed #{expected - seen}"
        end
      end
    end

    context 'with perform_meta_only' do
      let(:params) { { assignee_type: 'assigned' } }

      it 'returns only count without conversations' do
        result = conversation_finder.perform_meta_only
        expect(result).to have_key(:count)
        expect(result).not_to have_key(:conversations)
      end

      it 'returns the correct counts' do
        result = conversation_finder.perform_meta_only
        expect(result[:count]).to eq({
                                       mine_count: 2,
                                       assigned_count: 3,
                                       unassigned_count: 1,
                                       all_count: 4,
                                       archived_count: 0
                                     })
      end

      it 'returns same counts as perform' do
        meta_result = conversation_finder.perform_meta_only
        full_result = conversation_finder.perform
        expect(meta_result[:count]).to eq(full_result[:count])
      end
    end

    context 'with unattended' do
      let(:params) { { status: 'open', assignee_type: 'me', conversation_type: 'unattended' } }

      it 'returns unattended conversations' do
        create(:conversation, account: account, first_reply_created_at: Time.now.utc, assignee: user_1) # attended_conversation
        create(:conversation, account: account, first_reply_created_at: nil, assignee: user_1) # unattended_conversation_no_first_reply
        create(:conversation, account: account, first_reply_created_at: Time.now.utc,
                              assignee: user_1, waiting_since: Time.now.utc) # unattended_conversation_waiting_since

        result = conversation_finder.perform
        expect(result[:conversations].length).to be 2
      end
    end

    context 'with participating' do
      let(:params) { { status: 'open', assignee_type: 'all', conversation_type: 'participating' } }

      it 'excludes participating conversations from inboxes the user no longer has access to' do
        accessible_conversation = create(:conversation, account: account, inbox: inbox)
        revoked_conversation = create(:conversation, account: account, inbox: restricted_inbox)
        revoked_membership = create(:inbox_member, user: user_1, inbox: restricted_inbox)
        create(:conversation_participant, user: user_1, conversation: accessible_conversation, account: account)
        create(:conversation_participant, user: user_1, conversation: revoked_conversation, account: account)
        revoked_membership.destroy!

        result = conversation_finder.perform

        expect(result[:conversations].map(&:id)).to contain_exactly(accessible_conversation.id)
      end

      it 'excludes the inaccessible conversation from the meta counts too' do
        accessible_conversation = create(:conversation, account: account, inbox: inbox)
        revoked_conversation = create(:conversation, account: account, inbox: restricted_inbox)
        revoked_membership = create(:inbox_member, user: user_1, inbox: restricted_inbox)
        create(:conversation_participant, user: user_1, conversation: accessible_conversation, account: account)
        create(:conversation_participant, user: user_1, conversation: revoked_conversation, account: account)
        revoked_membership.destroy!

        result = conversation_finder.perform_meta_only

        expect(result[:count][:all_count]).to eq 1
      end
    end

    describe 'archived filtering' do
      let!(:archived_conversation) do
        create(:conversation, account: account, inbox: inbox, assignee: user_1, custom_archived: true)
      end

      it 'keeps non-archived conversations in the normal list and excludes archived ones' do
        non_archived = create(:conversation, account: account, inbox: inbox, assignee: user_1, custom_archived: false)

        result = described_class.new(user_1, { assignee_type: 'me', status: 'all' }).perform

        # Assert the non-archived one is present too: an empty list would otherwise pass the
        # exclusion check vacuously (cast(nil) once narrowed every normal tab to custom_archived: nil).
        expect(result[:conversations]).to include(non_archived)
        expect(result[:conversations]).not_to include(archived_conversation)
      end

      it 'returns only archived conversations when archived is true' do
        result = described_class.new(user_1, { archived: 'true', status: 'all' }).perform
        expect(result[:conversations]).to contain_exactly(archived_conversation)
      end

      it 'returns non-archived counts even when the archived tab is active' do
        # One extra non-archived conversation assigned to user_1 so counts are unambiguous
        create(:conversation, account: account, inbox: inbox, assignee: user_1, custom_archived: false)

        result = described_class.new(user_1, { archived: 'true', status: 'all' }).perform

        # The list must contain only the archived conversation
        expect(result[:conversations]).to contain_exactly(archived_conversation)

        # Counts must reflect non-archived conversations (would be 1 if scoped to archived).
        # Reference set routed through the same permission filter the finder uses.
        visible_non_archived = Conversations::PermissionFilterService.new(
          account.conversations.where(custom_archived: false), user_1, account
        ).perform
        expect(result[:count][:all_count]).to eq(visible_non_archived.count)
        expect(result[:count][:all_count]).not_to eq(1)

        # mine_count must not include the archived conversation
        expect(result[:count][:mine_count]).to eq(visible_non_archived.where(assignee_id: user_1.id).count)
      end
    end

    describe 'archived view ignores status and archived_count' do
      let!(:archived_open) do
        create(:conversation, account: account, inbox: inbox, assignee: user_1, status: :open, custom_archived: true)
      end
      let!(:archived_resolved) do
        create(:conversation, account: account, inbox: inbox, assignee: user_1, status: :resolved, custom_archived: true)
      end

      it 'returns archived conversations of any status, even with status=open' do
        result = described_class.new(user_1, { archived: 'true', status: 'open' }).perform
        expect(result[:conversations]).to contain_exactly(archived_open, archived_resolved)
      end

      it 'reports archived_count ignoring status' do
        result = described_class.new(user_1, { assignee_type: 'me', status: 'open' }).perform
        expect(result[:count][:archived_count]).to eq(2)
      end

      it 'keeps mine/all counts non-archived' do
        non_archived = create(:conversation, account: account, inbox: inbox, assignee: user_1, status: :open,
                                             custom_archived: false)
        result = described_class.new(user_1, { assignee_type: 'me', status: 'open' }).perform
        expect(result[:count][:all_count]).to eq(
          Conversations::PermissionFilterService.new(
            account.conversations.where(custom_archived: false, status: :open), user_1, account
          ).perform.count
        )
        expect(result[:conversations]).to include(non_archived)
      end
    end

    # The group consolidation puts its own tab counter in front of the finder's: an archived replica
    # must stay out of it, and a group archived in two inboxes is one archived entry.
    describe 'archived WhatsApp groups in a consolidated list' do
      let(:group) { create(:contact, account: account, identifier: '120363000000000078@g.us', group_type: :group, name: 'Obra') }
      let(:whatsapp_inboxes) do
        %w[+5511900000081 +5511900000082].map do |phone|
          create(:channel_whatsapp, account: account, phone_number: phone, provider: 'baileys', validate_provider_config: false,
                                    received_messages: false).inbox
        end
      end

      around { |example| with_modified_env(WHATSAPP_GROUPS_ENABLED: 'true') { example.run } }

      before do
        whatsapp_inboxes.each do |whatsapp_inbox|
          create(:inbox_member, user: user_1, inbox: whatsapp_inbox)
          row = ContactInbox.create!(inbox: whatsapp_inbox, contact: group, source_id: '120363000000000078', group_enabled: true)
          create(:conversation, account: account, inbox: whatsapp_inbox, contact: group, contact_inbox: row, group_type: :group,
                                assignee: user_1, custom_archived: true)
        end
      end

      it 'keeps the archived group out of the tab counts and counts it once as archived' do
        without_group = described_class.new(user_1, { status: 'open', inbox_id: inbox.id }).perform[:count]
        consolidated = described_class.new(user_1, { status: 'open' }).perform[:count]

        expect(consolidated[:mine_count]).to eq(without_group[:mine_count])
        expect(consolidated[:all_count]).to eq(without_group[:all_count])
        expect(consolidated[:archived_count]).to eq(1)
      end
    end
  end
end
