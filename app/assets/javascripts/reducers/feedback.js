import {
  RECEIVE_ARTICLE_FEEDBACK,
  POST_USER_FEEDBACK,
  ADDRESS_SUGGESTION,
  DELETE_USER_FEEDBACK
} from '../constants';

const initialState = {};

export default function feedback(state = initialState, action) {
  switch (action.type) {
    case RECEIVE_ARTICLE_FEEDBACK: {
      const newState = { ...state };
      newState[action.assignmentId] = action.data;
      return newState;
    }
    case POST_USER_FEEDBACK: {
      const data = state[action.assignmentId];
      const suggestion = {
        message: action.feedback,
        messageId: action.messageId,
        userId: action.userId,
        addressed: action.data.addressed
      };
      return { ...state, [action.assignmentId]: { ...data, custom: [...data.custom, suggestion] } };
    }
    case ADDRESS_SUGGESTION: {
      const data = state[action.assignmentId];
      const custom = data.custom.map(item => (item.messageId === action.messageId
        ? { ...item, addressed: true } : item));
      return { ...state, [action.assignmentId]: { ...data, custom } };
    }
    case DELETE_USER_FEEDBACK: {
      const newState = { ...state };
      newState[action.assignmentId].custom.splice(action.arrayId, 1);
      return newState;
    }
    default:
      return state;
  }
}
