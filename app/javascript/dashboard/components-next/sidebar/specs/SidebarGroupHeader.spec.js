import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import SidebarGroupHeader from '../SidebarGroupHeader.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({
    resolve: to => ({ href: typeof to === 'string' ? to : '/resolved' }),
  }),
}));

// A single reactive source backs both the badge dot and the count pill, as in
// the fork's Internal Chat item where `badge` and `count` point at the same
// getter (`internalChat/getUnreadCount`).
const unreadCount = ref(0);

vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => unreadCount,
}));

const mountHeader = props =>
  mount(SidebarGroupHeader, {
    props: { label: 'Panel', ...props },
    global: { stubs: { Icon: true } },
  });

beforeEach(() => {
  unreadCount.value = 0;
});

describe('SidebarGroupHeader', () => {
  describe('external link (fork)', () => {
    it('renders an anchor that opens the href in a new tab', () => {
      const wrapper = mountHeader({ href: 'https://panel.example.com' });
      const anchor = wrapper.find('a');

      expect(anchor.exists()).toBe(true);
      expect(anchor.attributes('href')).toBe('https://panel.example.com');
      expect(anchor.attributes('target')).toBe('_blank');
      expect(anchor.attributes('rel')).toBe('noopener noreferrer');
    });

    it('does not emit toggle on click (lets the browser follow the link)', async () => {
      const wrapper = mountHeader({ href: 'https://panel.example.com' });

      await wrapper.find('a').trigger('click');

      expect(wrapper.emitted('toggle')).toBeUndefined();
    });
  });

  describe('internal route', () => {
    it('keeps the in-app toggle and does not set target/rel', async () => {
      const wrapper = mountHeader({ to: '/inbox' });
      const anchor = wrapper.find('a');

      expect(anchor.attributes('target')).toBeUndefined();
      expect(anchor.attributes('rel')).toBeUndefined();

      await anchor.trigger('click');

      expect(wrapper.emitted('toggle')).toHaveLength(1);
    });
  });

  // The fork lights a brand (wine) dot on the icon when the `badge` getter is
  // positive. The Internal Chat item relies on this to flag unread messages.
  describe('unread badge dot', () => {
    const badgeProps = {
      to: '/internal-chat',
      icon: 'i-lucide-messages-square',
      getterKeys: { badge: 'internalChat/getUnreadCount' },
    };

    it('renders the brand dot when there are unread messages', () => {
      unreadCount.value = 3;
      const wrapper = mountHeader(badgeProps);

      expect(wrapper.find('.bg-n-brand').exists()).toBe(true);
    });

    it('does not render the brand dot when there are no unread messages', () => {
      unreadCount.value = 0;
      const wrapper = mountHeader(badgeProps);

      expect(wrapper.find('.bg-n-brand').exists()).toBe(false);
    });
  });
});
