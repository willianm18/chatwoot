import { shallowMount, flushPromises } from '@vue/test-utils';
import ComposeConversation from '../ComposeConversation.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';

const { dispatch, push, storeGetters, getterValues } = vi.hoisted(() => ({
  dispatch: vi.fn(),
  push: vi.fn(),
  storeGetters: {
    // A group contact (id 999) resolves to its existing group conversation (display_id 42).
    'contactConversations/getContactConversation': () => [
      { id: 42, group_type: 'group' },
    ],
  },
  getterValues: {
    // getContactById runs the contact through camelcaseKeys, so group_type arrives as groupType.
    'contacts/getContactById': {
      value: id =>
        Number(id) === 999
          ? { id: 999, groupType: 'group' }
          : { id: Number(id) },
    },
    'inboxes/getInboxes': { value: [] },
  },
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch, getters: storeGetters }),
  useMapGetter: key => getterValues[key],
  // The fork's per-inbox signatures read the current user and account through these.
  useStoreGetters: () => ({
    getCurrentUser: { value: {} },
    getCurrentAccountId: { value: 1 },
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ fetchSignatureFlagFromUISettings: vi.fn() }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: 1 } }),
}));

describe('ComposeConversation', () => {
  beforeEach(() => {
    dispatch.mockClear();
    push.mockClear();
  });

  it('routes a group contact Send message to its existing conversation', async () => {
    const wrapper = shallowMount(ComposeConversation, {
      props: { contactId: '999' },
      slots: { trigger: '<button class="trig" />' },
      // shallowMount does not render a stub's default slot by default, so use a stub that
      // renders it to reach the group-trigger interception.
      global: {
        stubs: {
          Popover: {
            name: 'Popover',
            template: '<div><slot :is-open="false" /></div>',
          },
        },
      },
    });

    await wrapper.find('span.inline-flex').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('contactConversations/get', '999');
    expect(push).toHaveBeenCalledTimes(1);
    expect(push.mock.calls[0][0].path).toContain('/conversations/42');
  });

  it('fetches the contactable inboxes of the contact when the popover opens', () => {
    const wrapper = shallowMount(ComposeConversation, {
      props: { contactId: '48213' },
    });

    wrapper.findComponent(Popover).vm.$emit('show');

    expect(dispatch).toHaveBeenCalledWith(
      'contacts/fetchContactableInbox',
      '48213'
    );
  });

  it('does not fetch contactable inboxes when no contact is preselected', () => {
    const wrapper = shallowMount(ComposeConversation);

    wrapper.findComponent(Popover).vm.$emit('show');

    expect(dispatch).toHaveBeenCalledWith('inboxes/get');
    expect(dispatch).not.toHaveBeenCalledWith(
      'contacts/fetchContactableInbox',
      expect.anything()
    );
  });
});
