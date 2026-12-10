import { getFilteredTickets, getOpenNeedHelpTickets, getOpenPriorityTickets } from '../../app/assets/javascripts/selectors';
import '../testHelper';

describe('ticket selectors', () => {
  const ticket = (id, subject, status, ownerId) => ({ id, subject, status, owner: { id: ownerId } });
  const myHelp = ticket(1, 'NeedHelpAlert', 0, 10);
  const othersHelp = ticket(2, 'NeedHelpAlert', 0, 20);
  const resolvedHelp = ticket(3, 'NeedHelpAlert', 2, 10);
  const routine = ticket(4, 'A question', 0, 10);
  const state = {
    tickets: {
      all: [myHelp, othersHelp, resolvedHelp, routine],
      filters: { owners: [{ value: 10 }], statuses: [{ value: 0 }] }
    }
  };

  test('getOpenNeedHelpTickets ignores the filters and other tickets', () => {
    expect(getOpenNeedHelpTickets(state)).toEqual([myHelp, othersHelp]);
  });

  describe('getOpenPriorityTickets', () => {
    const moveSubject = tag => `DeUserfyingAlert: Student moved article Lichen${tag} from sandbox into mainspace`;
    const flaggedMove = ticket(5, moveSubject(' (2 AI alerts)'), 0, 20);
    const forwardedMove = ticket(6, `Fwd: ${moveSubject(' (1 AI alerts)')}`, 0, 10);
    const plainMove = ticket(7, moveSubject(''), 0, 10);
    const resolvedMove = ticket(8, moveSubject(' (1 AI alerts)'), 2, 10);
    const noSubject = ticket(9, null, 0, 10);
    const priorityState = {
      tickets: {
        ...state.tickets,
        all: [myHelp, flaggedMove, forwardedMove, plainMove, resolvedMove, noSubject]
      }
    };

    test('lists open DeUserfyingAlert tickets with AI flags, ignoring the filters', () => {
      expect(getOpenPriorityTickets(priorityState)).toEqual([flaggedMove, forwardedMove]);
    });
  });

  test('getFilteredTickets still applies the owner and status filters', () => {
    expect(getFilteredTickets(state)).toEqual([myHelp, routine]);
  });
});
