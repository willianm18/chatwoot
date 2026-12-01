require 'rails_helper'

RSpec.describe Custom::Messages::ForwardService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'baileys', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:source_contact) { create(:contact, account: account, phone_number: '+5511988887777') }
  let(:source_contact_inbox) { create(:contact_inbox, contact: source_contact, inbox: inbox, source_id: '5511988887777') }
  let(:source_conversation) { create(:conversation, account: account, inbox: inbox, contact: source_contact, contact_inbox: source_contact_inbox) }
  let(:target_contact) { create(:contact, account: account, phone_number: '+5511999990000') }

  def forward(message_ids)
    described_class.new(
      conversation: source_conversation,
      message_ids: message_ids,
      target_contact: target_contact,
      user: agent
    ).perform
  end

  describe '#perform' do
    it 'forwards a text message as a new outgoing message in the target contact conversation' do
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: 'Comprovante em anexo')

      target = forward([message.id])

      expect(target.contact).to eq(target_contact)
      expect(target.inbox).to eq(inbox)
      forwarded = target.messages.outgoing.last
      expect(forwarded.content).to eq('Comprovante em anexo')
      expect(forwarded.content_attributes['forwarded']).to be(true)
    end

    it 'forwards attachments reusing the same blob (no re-upload)' do
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: '')
      attachment = message.attachments.new(account_id: account.id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/sample.png').open, filename: 'sample.png', content_type: 'image/png')
      attachment.save!

      target = forward([message.id])

      forwarded = target.messages.outgoing.last
      expect(forwarded.attachments.count).to eq(1)
      expect(forwarded.attachments.first.file.blob).to eq(attachment.file.blob)
    end

    it 'reuses an existing conversation with the target contact' do
      existing_ci = create(:contact_inbox, contact: target_contact, inbox: inbox, source_id: '5511999990000')
      existing_conversation = create(:conversation, account: account, inbox: inbox, contact: target_contact, contact_inbox: existing_ci)
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: 'oi')

      target = forward([message.id])

      expect(target.id).to eq(existing_conversation.id)
    end

    it 'reuses the existing conversation even when its source_id differs from the phone (BR 9th digit)' do
      # The contact stores the full number, but the native connector opened the thread with the
      # number WhatsApp delivered (no 9th digit), so the contact_inbox source_id does not match
      # phone_number.delete('+'). Deriving a source_id here used to open a duplicate conversation.
      existing_ci = create(:contact_inbox, contact: target_contact, inbox: inbox, source_id: '551199990000')
      existing_conversation = create(:conversation, account: account, inbox: inbox, contact: target_contact, contact_inbox: existing_ci)
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: 'oi')

      expect { forward([message.id]) }.not_to change(Conversation, :count)
      expect(forward([message.id]).id).to eq(existing_conversation.id)
    end

    it 'preserves the order of the forwarded messages' do
      first = create(:message, account: account, inbox: inbox, conversation: source_conversation, message_type: :incoming, content: 'um')
      second = create(:message, account: account, inbox: inbox, conversation: source_conversation, message_type: :incoming, content: 'dois')

      target = forward([first.id, second.id])

      contents = target.messages.outgoing.order(:created_at).pluck(:content)
      expect(contents).to eq(%w[um dois])
    end

    it 'refuses a non-session WhatsApp inbox' do
      cloud_channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
      cloud_conversation = create(:conversation, account: account, inbox: cloud_channel.inbox)
      message = create(:message, account: account, inbox: cloud_channel.inbox, conversation: cloud_conversation, content: 'x')

      expect do
        described_class.new(conversation: cloud_conversation, message_ids: [message.id], target_contact: target_contact, user: agent).perform
      end.to raise_error(ArgumentError, /native WhatsApp/)
    end

    it 'refuses a private note' do
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :outgoing, private: true, content: 'nota interna')

      expect { forward([message.id]) }.to raise_error(ArgumentError, /cannot be forwarded/)
    end

    it 'refuses a deleted message' do
      message = create(:message, account: account, inbox: inbox, conversation: source_conversation,
                                 message_type: :incoming, content: 'x', content_attributes: { deleted: true })

      expect { forward([message.id]) }.to raise_error(ArgumentError, /cannot be forwarded/)
    end

    it 'forwards a message that lives inside a group to an individual target' do
      group_conversation = create(:conversation, account: account, inbox: inbox, group_type: :group)
      message = create(:message, account: account, inbox: inbox, conversation: group_conversation,
                                 message_type: :incoming, content: 'repasse do grupo')

      target = described_class.new(conversation: group_conversation, message_ids: [message.id],
                                   target_contact: target_contact, user: agent).perform

      expect(target.contact).to eq(target_contact)
      expect(target.messages.outgoing.last.content).to eq('repasse do grupo')
    end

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
  end
end
