import { addressSuggestion } from '../../app/assets/javascripts/actions/feedback_action';
import { ADDRESS_SUGGESTION, API_FAIL } from '../../app/assets/javascripts/constants';
import API from '../../app/assets/javascripts/utils/api';

jest.mock('../../app/assets/javascripts/utils/api', () => ({
  addressSuggestion: jest.fn()
}));

describe('addressSuggestion', () => {
  it('waits for the server to save the selected suggestion', async () => {
    const dispatch = jest.fn();
    API.addressSuggestion.mockResolvedValueOnce();
    const pending = addressSuggestion(7, 12)(dispatch);
    expect(API.addressSuggestion).toHaveBeenCalledWith(7, 12);
    expect(dispatch).not.toHaveBeenCalled();
    await pending;
    expect(dispatch).toHaveBeenCalledWith({
      type: ADDRESS_SUGGESTION, assignmentId: 7, messageId: 12
    });
  });

  it('reports a failed save without marking the suggestion addressed', async () => {
    const dispatch = jest.fn();
    const error = new Error('Save failed');
    API.addressSuggestion.mockRejectedValueOnce(error);
    await addressSuggestion(7, 12)(dispatch);
    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith({ type: API_FAIL, data: error });
  });
});
