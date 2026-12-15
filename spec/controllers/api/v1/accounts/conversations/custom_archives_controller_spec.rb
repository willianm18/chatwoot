require 'rails_helper'

RSpec.describe 'Conversation Custom Archive API', type: :request do
  let!(:account) { create(:account) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:inbox) { create(:inbox, account: account) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  describe 'POST /api/v1/accounts/:account_id/conversations/:conversation_id/custom_archive' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: conversation.display_id)

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated agent with access to the conversation' do
      it 'archives the conversation and broadcasts the update' do
        expect(Rails.configuration.dispatcher).to receive(:dispatch)
          .with('conversation.updated', anything, anything).at_least(:once)

        post api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: conversation.display_id),
             headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.reload.custom_archived).to be(true)
      end
    end

    context 'when the conversation is a WhatsApp group the agent sees in several inboxes' do
      let(:group) { create(:contact, account: account, identifier: '120363000000000077@g.us', group_type: :group, name: 'Obra') }
      let(:whatsapp_inboxes) do
        %w[+5511900000071 +5511900000072 +5511900000073].map do |phone|
          create(:channel_whatsapp, account: account, phone_number: phone, provider: 'baileys', validate_provider_config: false,
                                    received_messages: false).inbox
        end
      end
      let!(:replicas) do
        whatsapp_inboxes.map do |whatsapp_inbox|
          row = ContactInbox.create!(inbox: whatsapp_inbox, contact: group, source_id: '120363000000000077', group_enabled: true)
          create(:conversation, account: account, inbox: whatsapp_inbox, contact: group, contact_inbox: row, group_type: :group)
        end
      end

      around { |example| with_modified_env(WHATSAPP_GROUPS_ENABLED: 'true') { example.run } }

      before do
        create(:inbox_member, user: agent, inbox: whatsapp_inboxes[0])
        create(:inbox_member, user: agent, inbox: whatsapp_inboxes[1])
      end

      it 'archives every replica the agent sees and leaves the others alone' do
        post api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: replicas[0].display_id),
             headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(replicas.map { |replica| replica.reload.custom_archived }).to eq([true, true, false])
      end

      it 'unarchives every replica the agent sees' do
        replicas.each { |replica| replica.update!(custom_archived: true) }

        delete api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: replicas[1].display_id),
               headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(replicas.map { |replica| replica.reload.custom_archived }).to eq([false, false, true])
      end
    end
  end

  describe 'DELETE /api/v1/accounts/:account_id/conversations/:conversation_id/custom_archive' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: conversation.display_id)

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated agent with access to the conversation' do
      it 'unarchives the conversation and broadcasts the update' do
        conversation.update!(custom_archived: true)

        expect(Rails.configuration.dispatcher).to receive(:dispatch)
          .with('conversation.updated', anything, anything).at_least(:once)

        delete api_v1_account_conversation_custom_archive_url(account_id: account.id, conversation_id: conversation.display_id),
               headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.reload.custom_archived).to be(false)
      end
    end
  end
end
