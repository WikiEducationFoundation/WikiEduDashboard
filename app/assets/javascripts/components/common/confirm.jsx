import React, { useEffect, useRef, useState } from 'react';
import { useDispatch, useSelector } from 'react-redux';

import Modal from './modal.jsx';
import TextInput from './text_input.jsx';
import { confirmAction, cancelAction } from '../../actions';

const Confirm = () => {
  const dispatch = useDispatch();

  const confirmationActive = useSelector(state => state.confirm.confirmationActive);
  const destructive = useSelector(state => state.confirm.destructive);
  const confirmMessage = useSelector(state => state.confirm.confirmMessage);
  const explanation = useSelector(state => state.confirm.explanation);
  const onConfirm = useSelector(state => state.confirm.onConfirm);
  const showInput = useSelector(state => state.confirm.showInput);
  const warningMessage = useSelector(state => state.confirm.warningMessage);

  const [userInput, setUserInput] = useState('');

  const cancelButton = useRef(null);
  const confirmButton = useRef(null);
  const trigger = useRef(null);

  useEffect(() => {
    if (confirmationActive) {
      if (destructive) trigger.current = document.activeElement;
      const initialFocus = destructive ? cancelButton : confirmButton;
      initialFocus.current?.focus();
    } else {
      trigger.current = null;
    }
  }, [confirmationActive, destructive]);

  const keepFocusInDialog = (event) => {
    if (!destructive || showInput || event.key !== 'Tab') return;
    const first = cancelButton.current;
    const last = confirmButton.current;
    if (event.currentTarget === (event.shiftKey ? first : last)) {
      event.preventDefault();
      (event.shiftKey ? last : first).focus();
    }
  };

  const onConfirmClick = () => {
    onConfirm(userInput);
    dispatch(confirmAction());
  };

  const onCancel = () => {
    if (destructive) trigger.current?.focus();
    dispatch(cancelAction());
  };

  const onChange = (_valueKey, value) => {
    setUserInput(value);
  };

  if (!confirmationActive) { return <div />; }

  return (
    <Modal
      modalClass="confirm-modal-overlay"
      ariaLabelledBy="confirm-message"
      onClose={destructive ? onCancel : undefined}
    >
      <div className="confirm-modal">
        {explanation && (
          <div className="confirm-explanation">
            {explanation}
            <br />
            <br />
          </div>
        )}
        {showInput ? (
          <>
            <div id="confirm-message">
              {confirmMessage}
            </div>
            <div>
              <TextInput
                value={userInput}
                value_key="userInput"
                onChange={onChange}
                editable
              />
            </div>
          </>
        ) : (
          <p id="confirm-message">{confirmMessage}</p>
        )}

        {warningMessage && (
          <div className="warning slim">
            <p dangerouslySetInnerHTML={{ __html: warningMessage }} />
          </div>
        )}
        {!showInput && <br />}
        <div className="pop_container pull-right">
          <button ref={cancelButton} className="button ghost-button" onClick={onCancel} onKeyDown={keepFocusInDialog}>
            {I18n.t('application.cancel')}
          </button>
          <button ref={confirmButton} className="button dark" onClick={onConfirmClick} onKeyDown={keepFocusInDialog}>
            {I18n.t('application.confirm')}
          </button>
        </div>
      </div>
    </Modal>
  );
};

export default (Confirm);
